import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/controllers/billing_service.dart';

/// The VIP entry points must never quote a currency Google Play did not give
/// us. The settings row used to hard-code "from $1.99", so an Indian buyer saw
/// USD there and a rupee price on the VIP page itself — and being `const`, the
/// string could never track Play Console at all.
void main() {
  test('omits the price entirely until Play answers', () {
    expect(vipTeaserFor(null), 'Every episode unlocked, no ads',
        reason: 'quoting the USD fallback would misprice every non-US buyer');
  });

  test('quotes the localized Play price when it has loaded', () {
    expect(
      vipTeaserFor('₹149.00'),
      'Every episode unlocked, no ads — from ₹149.00',
    );
  });

  test('passes any currency through untouched', () {
    expect(vipTeaserFor(r'$1.99'), r'Every episode unlocked, no ads — from $1.99');
  });
}
