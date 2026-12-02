import '../catalog/model.dart';
import '../riot/wallet.dart';

/// Riot's store item types (ItemTypeID). The id each type carries differs: skins use the level-1 id,
/// buddies use a buddy-level id, cards/sprays/titles/flex use their own id.
enum ItemKind {
  skin('e7c63390-eda7-46e0-bb7a-a6abdacd2433'),
  chroma('3ad1b2b2-acdb-4524-852f-954a76ddae0a'),
  buddy('dd3bf334-87f3-40bd-b043-682a57a8dc3a'),
  card('3f296c07-64c3-494c-923b-fe692a4fa1bd'),
  spray('d5f120f8-ff8c-4aac-92ea-f2b5acbe9475'),
  title('de7caa6b-adf7-4588-bbd1-143831e786c6'),
  flex('03a572de-4234-31ed-d344-ababa488f981'),
  other('');

  const ItemKind(this.typeId);
  final String typeId;

  static ItemKind of(String typeId) => values.firstWhere((k) => k.typeId == typeId, orElse: () => other);
}

/// One of the four daily skins. Riot's OfferID is the skin's level-1 id; the catalog turns it into a skin.
final class DailyOffer {
  const DailyOffer({required this.offerId, required this.vp});
  final SkinLevelId offerId;
  final int vp;
}

final class BundleItem {
  const BundleItem({
    required this.kind,
    required this.itemId,
    required this.amount,
    required this.basePrice,
    required this.discountedPrice,
  });
  final ItemKind kind;
  final String itemId;
  final int amount, basePrice, discountedPrice;
}

final class FeaturedBundle {
  const FeaturedBundle({
    required this.assetId,
    required this.items,
    required this.totalBase,
    required this.totalDiscounted,
    required this.expiresAt,
    required this.wholesaleOnly,
  });

  /// Matches valorant-api.com `/v1/bundles` uuid (art and name).
  final String assetId;
  final List<BundleItem> items;
  final int totalBase, totalDiscounted;
  final DateTime expiresAt;

  /// Only sold as a whole bundle, not item by item.
  final bool wholesaleOnly;
}

final class NightMarketOffer {
  const NightMarketOffer({required this.offerId, required this.basePrice, required this.price, required this.seen});
  final SkinLevelId offerId;
  final int basePrice, price;

  /// Riot's own "revealed" flag. The app's tap-to-reveal is local only and never writes back.
  final bool seen;

  /// Computed from the prices: Riot's DiscountPercent field is undocumented as fraction vs. whole number.
  int get discountPercent => basePrice == 0 ? 0 : (100 * (basePrice - price) / basePrice).round();
}

final class NightMarket {
  const NightMarket({required this.offers, required this.expiresAt});
  final List<NightMarketOffer> offers;
  final DateTime expiresAt;
}

/// One accessory-store slot: a card, spray, buddy, title or flex item, priced in Kingdom Credits.
final class AccessoryOffer {
  const AccessoryOffer({required this.kind, required this.itemId, required this.kc});
  final ItemKind kind;
  final String itemId;
  final int kc;
}

final class AccessoryStore {
  const AccessoryStore({required this.offers, required this.expiresAt});
  final List<AccessoryOffer> offers;
  final DateTime expiresAt;
}

final class Shop {
  const Shop({
    required this.daily,
    required this.dailyExpiresAt,
    required this.bundles,
    required this.nightMarket,
    required this.accessories,
    required this.fetchedAt,
  });
  final List<DailyOffer> daily;
  final DateTime dailyExpiresAt, fetchedAt;
  final List<FeaturedBundle> bundles;

  /// Null outside Night Market events (the `BonusStore` key is absent then).
  final NightMarket? nightMarket;

  /// Null when the response has no `AccessoryStore` key.
  final AccessoryStore? accessories;

  /// Soonest section expiry strictly after [fetchedAt], so a bundle or event ending before the daily reset
  /// invalidates the cached storefront without letting an already-expired 0 s entry cause a refetch loop.
  DateTime get expiresAt {
    final upcoming = [
      dailyExpiresAt,
      for (final b in bundles) b.expiresAt,
      if (nightMarket case final n?) n.expiresAt,
      if (accessories case final a?) a.expiresAt,
    ].where((t) => t.isAfter(fetchedAt));
    if (upcoming.isEmpty) return dailyExpiresAt;
    return upcoming.reduce((a, b) => a.isBefore(b) ? a : b);
  }
}

int _vp(Object? costMap) => ((costMap as Map?)?[vpCurrency] as num?)?.toInt() ?? 0;
int _int(Object? n) => (n as num?)?.toInt() ?? 0;
DateTime _after(DateTime t, Object? seconds) => t.add(Duration(seconds: _int(seconds)));

/// Parses storefront v3. Every expiry comes from Riot's own countdowns, not a hardcoded 00:00 UTC.
Shop parseShop(Object? json, {required DateTime fetchedAt}) {
  final raw = json! as Map<String, dynamic>;
  final panel = raw['SkinsPanelLayout'] as Map<String, dynamic>;
  final featured = raw['FeaturedBundle'] as Map<String, dynamic>?;
  final bonus = raw['BonusStore'] as Map<String, dynamic>?;
  final accessory = raw['AccessoryStore'] as Map<String, dynamic>?;

  return Shop(
    daily: [
      for (final o in (panel['SingleItemStoreOffers'] as List).cast<Map<String, dynamic>>())
        DailyOffer(offerId: SkinLevelId(o['OfferID'] as String), vp: _vp(o['Cost'])),
    ],
    dailyExpiresAt: _after(fetchedAt, panel['SingleItemOffersRemainingDurationInSeconds']),
    bundles: [
      // `Bundles` lists every active bundle; the older single `Bundle` field only holds one of them.
      for (final b in ((featured?['Bundles'] as List?) ?? const []).cast<Map<String, dynamic>>())
        FeaturedBundle(
          assetId: b['DataAssetID'] as String,
          items: [
            for (final i in (b['Items'] as List).cast<Map<String, dynamic>>())
              BundleItem(
                kind: ItemKind.of((i['Item'] as Map)['ItemTypeID'] as String),
                itemId: (i['Item'] as Map)['ItemID'] as String,
                amount: _int((i['Item'] as Map)['Amount']),
                basePrice: _int(i['BasePrice']),
                discountedPrice: _int(i['DiscountedPrice']),
              ),
          ],
          totalBase: _vp(b['TotalBaseCost']),
          totalDiscounted: _vp(b['TotalDiscountedCost']),
          expiresAt: _after(fetchedAt, b['DurationRemainingInSeconds']),
          wholesaleOnly: b['WholesaleOnly'] == true || b['WholesaleOnly'] == 1,
        ),
    ],
    nightMarket: bonus == null
        ? null
        : NightMarket(
            offers: [
              for (final o in (bonus['BonusStoreOffers'] as List).cast<Map<String, dynamic>>())
                NightMarketOffer(
                  offerId: SkinLevelId((o['Offer'] as Map)['OfferID'] as String),
                  basePrice: _vp((o['Offer'] as Map)['Cost']),
                  price: _vp(o['DiscountCosts']),
                  seen: o['IsSeen'] == true || o['IsSeen'] == 1,
                ),
            ],
            expiresAt: _after(fetchedAt, bonus['BonusStoreRemainingDurationInSeconds']),
          ),
    accessories: accessory == null
        ? null
        : AccessoryStore(
            offers: [
              for (final o in ((accessory['AccessoryStoreOffers'] as List?) ?? const []).cast<Map<String, dynamic>>())
                // Each offer grants one item; Rewards is a list only by Riot's general offer format.
                if (((o['Offer'] as Map)['Rewards'] as List).firstOrNull case final Map<String, dynamic> reward)
                  AccessoryOffer(
                    kind: ItemKind.of(reward['ItemTypeID'] as String),
                    itemId: reward['ItemID'] as String,
                    kc: _int(((o['Offer'] as Map)['Cost'] as Map?)?[kingdomCreditsCurrency]),
                  ),
            ],
            expiresAt: _after(fetchedAt, accessory['AccessoryStoreRemainingDurationInSeconds']),
          ),
    fetchedAt: fetchedAt,
  );
}

/// Store items and bundles the catalog can't render yet (e.g. released before valorant-api.com updated).
Iterable<String> unresolvedShopIds(Shop shop, Catalog catalog) => [
      for (final o in shop.daily)
        if (!catalog.levelToSkin.containsKey(o.offerId)) o.offerId.value,
      for (final o in shop.nightMarket?.offers ?? const <NightMarketOffer>[])
        if (!catalog.levelToSkin.containsKey(o.offerId)) o.offerId.value,
      for (final b in shop.bundles) ...[
        if (catalog.bundles[b.assetId]?.banner == null) b.assetId,
        for (final i in b.items)
          if (i.kind != ItemKind.other && describeItem(catalog, i.kind, i.itemId) == null) i.itemId,
      ],
      for (final o in shop.accessories?.offers ?? const <AccessoryOffer>[])
        if (o.kind != ItemKind.other && describeItem(catalog, o.kind, o.itemId) == null) o.itemId,
    ];

/// What to show for any store item: a name and a picture, resolved through the catalog.
/// Null when the catalog doesn't know it yet.
({String name, String? icon})? describeItem(Catalog catalog, ItemKind kind, String id) {
  switch (kind) {
    case ItemKind.skin:
      final skin = catalog.skins[catalog.levelToSkin[SkinLevelId(id)]];
      return skin == null ? null : (name: skin.name, icon: skin.icon);
    case ItemKind.chroma:
      final skin = catalog.skins[catalog.chromaToSkin[ChromaId(id)]];
      final chroma = skin?.chromas.where((c) => c.id == ChromaId(id)).firstOrNull;
      return chroma == null ? null : (name: chroma.name, icon: chroma.image ?? skin!.icon);
    case ItemKind.card:
      final c = catalog.cards[id];
      return c == null ? null : (name: c.name, icon: c.icon);
    case ItemKind.buddy || ItemKind.spray || ItemKind.title || ItemKind.flex:
      final a = switch (kind) {
        ItemKind.buddy => catalog.buddies[id],
        ItemKind.spray => catalog.sprays[id],
        ItemKind.flex => catalog.flex[id],
        _ => catalog.titles[id],
      };
      return a == null ? null : (name: a.name, icon: a.icon);
    case ItemKind.other:
      return null;
  }
}
