# Meltiew+ checkout and grants

Meltiew+ is one prepaid calendar month (100.00 RUB) or one prepaid calendar year (700.00 RUB). The checkout and API work in whole minor units and renewal is manual. There is no stored mandate, card data, recurring debit, or automatic invoice. A second paid term follows the current unrevoked term rather than replacing it. The UTC expiration keeps the payment time of day and clamps the date when a month has fewer days.

The owner can opt in using the admin payments setting `plus_enabled` (or the separate `ROLLYPAY_PLUS_ENABLED=1` deployment setting). It is off by default. Existing RollyPay settings are not changed. Plus checkout additionally needs an available official store configuration and is off when RollyPay test mode is configured. Signed test-mode events cannot activate real Plus. New Pieces packs are no longer sold; historical order status and legitimate settlement/returns remain supported.

The signed provider callback is the only fulfillment path. Before enabling live checkout, the operator should confirm that the terminal sends signed events to the existing `/api/payments/rollypay/callback` endpoint and supports both prices and intended RUB methods. Redirects and repeated status reads do not grant anything. Refunds/chargebacks revoke only the associated order. Other paid terms keep their entitlement: if an unpaid gap would remain, not-yet-started terms move forward without changing terms already in progress. A late successful event can settle a previously expired but unreversed order, and cannot reactivate a reversed invoice.

The first signed-in entry of the UTC day credits 2 Pieces, or 12 with Meltiew+. The day resets at 00:00 UTC. If Plus becomes active after the base grant, the next authenticated account refresh credits only the gap. A refund or expiration never subtracts daily Pieces already claimed. Orbs and Studio’s separate creator-visit rewards are unaffected by this daily grant.

The official integration references are [payments](https://docs.rollypay.io/api/payments/), [merchant authentication](https://docs.rollypay.io/api/authentication/), and [signed callbacks](https://docs.rollypay.io/api/callbacks/). The separate [recurring API](https://docs.rollypay.io/api/recurring/) is not used.

Run `node --test server/test/meltiew_plus*.test.js` with the normal server dependencies already installed. Tests use synthetic orders, fresh databases, and a local-only RollyPay emulation; they neither open the returned pay form nor contact a provider sandbox or merchant terminal.
