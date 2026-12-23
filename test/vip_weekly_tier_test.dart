import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/controllers/billing_service.dart';

/// The weekly plan (ADBLOCK_API.md, section 3): a cheap first step for the
/// people whose ad blocker keeps them from the free path.
void main() {
  test('the weekly plan is offered first, with its fallback price', () {
    final first = kVipTiers.first;
    expect(first.id, 'mugen_vip_1w');
    expect(first.fallbackPrice, r'$1.49');
    expect(first.label, '1 Week');
    expect(first.badge, 'Try for a week');
  });

  test('the longer plans are still there', () {
    expect(kVipTiers.map((t) => t.id),
        ['mugen_vip_1w', 'mugen_vip_1m', 'mugen_vip_3m', 'mugen_vip_12m']);
  });

  test('every product id is unique and Play-shaped', () {
    final ids = kVipTiers.map((t) => t.id).toList();
    expect(ids.toSet(), hasLength(ids.length));
    for (final id in ids) {
      expect(id, matches(RegExp(r'^[a-z0-9_]+$')));
    }
  });

  test('the teaser quotes the weekly price once Play has answered', () {
    expect(vipTeaserFor(null), 'Every episode unlocked, no ads');
    expect(vipTeaserFor('₹75'), 'Every episode unlocked, no ads — from ₹75');
  });
}
