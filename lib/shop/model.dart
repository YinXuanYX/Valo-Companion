import '../catalog/model.dart';
import '../riot/wallet.dart';

/// One of the four daily skins. Riot's OfferID is the skin's level-1 id; the catalog turns it into a skin.
final class DailyOffer {
  const DailyOffer({required this.offerId, required this.vp});
  final SkinLevelId offerId;
  final int vp;
}

/// The parsed storefront. [raw] is kept for P6 (bundles, Night Market) so they need no second request.
final class Shop {
  const Shop({required this.daily, required this.dailyExpiresAt, required this.fetchedAt, required this.raw});
  final List<DailyOffer> daily;
  final DateTime dailyExpiresAt, fetchedAt;
  final Map<String, dynamic> raw;
}

/// Parses storefront v3. The reset time comes from Riot's own countdown, not a hardcoded 00:00 UTC.
Shop parseShop(Object? json, {required DateTime fetchedAt}) {
  final raw = json! as Map<String, dynamic>;
  final panel = raw['SkinsPanelLayout'] as Map<String, dynamic>;
  final remaining = (panel['SingleItemOffersRemainingDurationInSeconds'] as num).toInt();
  return Shop(
    daily: [
      for (final o in (panel['SingleItemStoreOffers'] as List).cast<Map<String, dynamic>>())
        DailyOffer(
          offerId: SkinLevelId(o['OfferID'] as String),
          vp: ((o['Cost'] as Map?)?[vpCurrency] as num?)?.toInt() ?? 0,
        ),
    ],
    dailyExpiresAt: fetchedAt.add(Duration(seconds: remaining)),
    fetchedAt: fetchedAt,
    raw: raw,
  );
}

/// Offers the catalog can't name yet (e.g. a skin released before valorant-api.com updated).
Iterable<DailyOffer> unresolvedOffers(Shop shop, Catalog catalog) =>
    shop.daily.where((o) => !catalog.levelToSkin.containsKey(o.offerId));
