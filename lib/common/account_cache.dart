/// Every per-account cache file under the app's files dir. Sign-out deletes all of them, so a new resource must
/// be added here (and not invent its own file name) to be wiped.
enum AccountCache {
  storefront('storefront.json'),
  wallet('wallet.json'),
  loadout('loadout.json'),
  owned('owned.json'),
  ownedAccessories('owned_accessories.json'),
  offers('offers.json'),
  profile('profile.json'),
  reveals('reveals.json'),
  matches('matches.json');

  const AccountCache(this.file);
  final String file;
}
