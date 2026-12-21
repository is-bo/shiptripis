# Wassla mobile design review

[Implementation plan](PLAN.md) · [French review PDF](Wassla-revue-mobile-FR.pdf) · [59-route audit](AUDIT.md) · [Interactive gallery](index.html)

## Style A

![Style A in French across Home, Journey, My parcels and Profile](style-a.png)

The [implementation plan](PLAN.md#style-a-across-all-59-routes) starts with the shared white surfaces, navy headers, outlined tickets, colored actions and dark theme. The [French PDF](Wassla-revue-mobile-FR.pdf) shows all 59 routes, with 108 views in each theme. **Maquette** identifies a proposed layout. **Présentation actualisée** identifies a retained layout with the new styling. All examples use fictional data.

For the interactive gallery, open `docs/mobile-ux/index.html` in a browser from a local checkout. It includes language and theme controls, full-size views and comparisons with the current app.

[Schedule changes, disputes and notification settings](review-changes.png) · [Boost](boost.png) · [Journey and Messages](journey-messages.png)

## Browse on GitHub

Choose a screen and language below. Each link opens a Flutter render. Some screens appear in more than one group. The last group preserves earlier form designs for comparison.

### Send a parcel

| Screen | French | English | Arabic |
|---|---|---|---|
| 1 · Set dates | [Light](screens/parcel-dates-fr-light.png) · [Dark](screens/parcel-dates-fr-dark.png) | [Light](screens/parcel-dates-en-light.png) · [Dark](screens/parcel-dates-en-dark.png) | [Light](screens/parcel-dates-ar-light.png) · [Dark](screens/parcel-dates-ar-dark.png) |
| 2 · Add items | [Light](screens/parcel-item-fr-light.png) · [Dark](screens/parcel-item-fr-dark.png) | [Light](screens/parcel-item-en-light.png) · [Dark](screens/parcel-item-en-dark.png) | [Light](screens/parcel-item-ar-light.png) · [Dark](screens/parcel-item-ar-dark.png) |
| 3 · Review | [Light](screens/parcel-checks-fr-light.png) · [Dark](screens/parcel-checks-fr-dark.png) | [Light](screens/parcel-checks-en-light.png) · [Dark](screens/parcel-checks-en-dark.png) | [Light](screens/parcel-checks-ar-light.png) · [Dark](screens/parcel-checks-ar-dark.png) |
| 2 · Boxed or bulky | [Light](screens/parcel-bulky-fr-light.png) · [Dark](screens/parcel-bulky-fr-dark.png) | [Light](screens/parcel-bulky-en-light.png) · [Dark](screens/parcel-bulky-en-dark.png) | [Light](screens/parcel-bulky-ar-light.png) · [Dark](screens/parcel-bulky-ar-dark.png) |
| 2 · Electronics | [Light](screens/parcel-electronic-fr-light.png) · [Dark](screens/parcel-electronic-fr-dark.png) | [Light](screens/parcel-electronic-en-light.png) · [Dark](screens/parcel-electronic-en-dark.png) | [Light](screens/parcel-electronic-ar-light.png) · [Dark](screens/parcel-electronic-ar-dark.png) |
| 3 · When size affects price | [Light](screens/parcel-size-price-fr-light.png) · [Dark](screens/parcel-size-price-fr-dark.png) | [Light](screens/parcel-size-price-en-light.png) · [Dark](screens/parcel-size-price-en-dark.png) | [Light](screens/parcel-size-price-ar-light.png) · [Dark](screens/parcel-size-price-ar-dark.png) |
| 1 · Pick a route | [Light](screens/parcel-start-fr-light.png) · [Dark](screens/parcel-start-fr-dark.png) | [Light](screens/parcel-start-en-light.png) · [Dark](screens/parcel-start-en-dark.png) | [Light](screens/parcel-start-ar-light.png) · [Dark](screens/parcel-start-ar-dark.png) |
| 2 · Choose a category | [Light](screens/parcel-types-fr-light.png) · [Dark](screens/parcel-types-fr-dark.png) | [Light](screens/parcel-types-en-light.png) · [Dark](screens/parcel-types-en-dark.png) | [Light](screens/parcel-types-ar-light.png) · [Dark](screens/parcel-types-ar-dark.png) |
| 2 · Documents only | [Light](screens/parcel-docs-fr-light.png) · [Dark](screens/parcel-docs-fr-dark.png) | [Light](screens/parcel-docs-en-light.png) · [Dark](screens/parcel-docs-en-dark.png) | [Light](screens/parcel-docs-ar-light.png) · [Dark](screens/parcel-docs-ar-dark.png) |
| 3 · Details open | [Light](screens/parcel-review-fr-light.png) · [Dark](screens/parcel-review-fr-dark.png) | [Light](screens/parcel-review-en-light.png) · [Dark](screens/parcel-review-en-dark.png) | [Light](screens/parcel-review-ar-light.png) · [Dark](screens/parcel-review-ar-dark.png) |

### Add a journey

| Screen | French | English | Arabic |
|---|---|---|---|
| 1 · Route | [Light](screens/trip-start-fr-light.png) · [Dark](screens/trip-start-fr-dark.png) | [Light](screens/trip-start-en-light.png) · [Dark](screens/trip-start-en-dark.png) | [Light](screens/trip-start-ar-light.png) · [Dark](screens/trip-start-ar-dark.png) |
| 2 · Transport and times | [Light](screens/trip-flight-fr-light.png) · [Dark](screens/trip-flight-fr-dark.png) | [Light](screens/trip-flight-en-light.png) · [Dark](screens/trip-flight-en-dark.png) | [Light](screens/trip-flight-ar-light.png) · [Dark](screens/trip-flight-ar-dark.png) |
| 3 · Capacity | [Light](screens/trip-space-fr-light.png) · [Dark](screens/trip-space-fr-dark.png) | [Light](screens/trip-space-en-light.png) · [Dark](screens/trip-space-en-dark.png) | [Light](screens/trip-space-ar-light.png) · [Dark](screens/trip-space-ar-dark.png) |
| 4 · Review | [Light](screens/trip-review-fr-light.png) · [Dark](screens/trip-review-fr-dark.png) | [Light](screens/trip-review-en-light.png) · [Dark](screens/trip-review-en-dark.png) | [Light](screens/trip-review-ar-light.png) · [Dark](screens/trip-review-ar-dark.png) |
| 2 · Connecting drive | [Light](screens/trip-drive-fr-light.png) · [Dark](screens/trip-drive-fr-dark.png) | [Light](screens/trip-drive-en-light.png) · [Dark](screens/trip-drive-en-dark.png) | [Light](screens/trip-drive-ar-light.png) · [Dark](screens/trip-drive-ar-dark.png) |
| 3 · Optional times | [Light](screens/trip-meet-fr-light.png) · [Dark](screens/trip-meet-fr-dark.png) | [Light](screens/trip-meet-en-light.png) · [Dark](screens/trip-meet-en-dark.png) | [Light](screens/trip-meet-ar-light.png) · [Dark](screens/trip-meet-ar-dark.png) |

### Boost

| Screen | French | English | Arabic |
|---|---|---|---|
| First Boost | [Light](screens/boost-first-fr-light.png) · [Dark](screens/boost-first-fr-dark.png) | [Light](screens/boost-first-en-light.png) · [Dark](screens/boost-first-en-dark.png) | [Light](screens/boost-first-ar-light.png) · [Dark](screens/boost-first-ar-dark.png) |
| Increase a Boost | [Light](screens/boost-fr-light.png) · [Dark](screens/boost-fr-dark.png) | [Light](screens/boost-en-light.png) · [Dark](screens/boost-en-dark.png) | [Light](screens/boost-ar-light.png) · [Dark](screens/boost-ar-dark.png) |
| Review price | [Light](screens/boost-quote-fr-light.png) · [Dark](screens/boost-quote-fr-dark.png) | [Light](screens/boost-quote-en-light.png) · [Dark](screens/boost-quote-en-dark.png) | [Light](screens/boost-quote-ar-light.png) · [Dark](screens/boost-quote-ar-dark.png) |
| Payment confirmed | [Light](screens/boost-paid-fr-light.png) · [Dark](screens/boost-paid-fr-dark.png) | [Light](screens/boost-paid-en-light.png) · [Dark](screens/boost-paid-en-dark.png) | [Light](screens/boost-paid-ar-light.png) · [Dark](screens/boost-paid-ar-dark.png) |

### Schedule changes

| Screen | French | English | Arabic |
|---|---|---|---|
| Edit local times | [Light](screens/times-fr-light.png) · [Dark](screens/times-fr-dark.png) | [Light](screens/times-en-light.png) · [Dark](screens/times-en-dark.png) | [Light](screens/times-ar-light.png) · [Dark](screens/times-ar-dark.png) |
| Check the impact | [Light](screens/times-review-fr-light.png) · [Dark](screens/times-review-fr-dark.png) | [Light](screens/times-review-en-light.png) · [Dark](screens/times-review-en-dark.png) | [Light](screens/times-review-ar-light.png) · [Dark](screens/times-review-ar-dark.png) |
| Reply to a proposal | [Light](screens/change-fr-light.png) · [Dark](screens/change-fr-dark.png) | [Light](screens/change-en-light.png) · [Dark](screens/change-en-dark.png) | [Light](screens/change-ar-light.png) · [Dark](screens/change-ar-dark.png) |
| Confirm a refusal | [Light](screens/change-confirm-fr-light.png) · [Dark](screens/change-confirm-fr-dark.png) | [Light](screens/change-confirm-en-light.png) · [Dark](screens/change-confirm-en-dark.png) | [Light](screens/change-confirm-ar-light.png) · [Dark](screens/change-confirm-ar-dark.png) |
| After declining | [Light](screens/change2-fr-light.png) · [Dark](screens/change2-fr-dark.png) | [Light](screens/change2-en-light.png) · [Dark](screens/change2-en-dark.png) | [Light](screens/change2-ar-light.png) · [Dark](screens/change2-ar-dark.png) |

### Open a dispute

| Screen | French | English | Arabic |
|---|---|---|---|
| Required fields | [Light](screens/problem-fr-light.png) · [Dark](screens/problem-fr-dark.png) | [Light](screens/problem-en-light.png) · [Dark](screens/problem-en-dark.png) | [Light](screens/problem-ar-light.png) · [Dark](screens/problem-ar-dark.png) |
| Before submitting | [Light](screens/problem3-fr-light.png) · [Dark](screens/problem3-fr-dark.png) | [Light](screens/problem3-en-light.png) · [Dark](screens/problem3-en-dark.png) | [Light](screens/problem3-ar-light.png) · [Dark](screens/problem3-ar-dark.png) |

### Notification settings

| Screen | French | English | Arabic |
|---|---|---|---|
| Phone permission | [Light](screens/push-fr-light.png) · [Dark](screens/push-fr-dark.png) | [Light](screens/push-en-light.png) · [Dark](screens/push-en-dark.png) | [Light](screens/push-ar-light.png) · [Dark](screens/push-ar-dark.png) |
| After activation | [Light](screens/push2-fr-light.png) · [Dark](screens/push2-fr-dark.png) | [Light](screens/push2-en-light.png) · [Dark](screens/push2-en-dark.png) | [Light](screens/push2-ar-light.png) · [Dark](screens/push2-ar-dark.png) |

### Journey & inbox

| Screen | French | English | Arabic |
|---|---|---|---|
| Journey with bookings | [Light](screens/active-fr-light.png) · [Dark](screens/active-fr-dark.png) | [Light](screens/active-en-light.png) · [Dark](screens/active-en-dark.png) | [Light](screens/active-ar-light.png) · [Dark](screens/active-ar-dark.png) |
| Messages | [Light](screens/messages-fr-light.png) · [Dark](screens/messages-fr-dark.png) | [Light](screens/messages-en-light.png) · [Dark](screens/messages-en-dark.png) | [Light](screens/messages-ar-light.png) · [Dark](screens/messages-ar-dark.png) |
| Trip details | [Light](screens/trip-info-fr-light.png) · [Dark](screens/trip-info-fr-dark.png) | [Light](screens/trip-info-en-light.png) · [Dark](screens/trip-info-en-dark.png) | [Light](screens/trip-info-ar-light.png) · [Dark](screens/trip-info-ar-dark.png) |
| Journey | [Light](screens/journey-fr-light.png) · [Dark](screens/journey-fr-dark.png) | [Light](screens/journey-en-light.png) · [Dark](screens/journey-en-dark.png) | [Light](screens/journey-ar-light.png) · [Dark](screens/journey-ar-dark.png) |

### Daily use

| Screen | French | English | Arabic |
|---|---|---|---|
| My parcels | [Light](screens/parcels-fr-light.png) · [Dark](screens/parcels-fr-dark.png) | [Light](screens/parcels-en-light.png) · [Dark](screens/parcels-en-dark.png) | [Light](screens/parcels-ar-light.png) · [Dark](screens/parcels-ar-dark.png) |
| Home | [Light](screens/home-fr-light.png) · [Dark](screens/home-fr-dark.png) | [Light](screens/home-en-light.png) · [Dark](screens/home-en-dark.png) | [Light](screens/home-ar-light.png) · [Dark](screens/home-ar-dark.png) |
| My trips | [Light](screens/trips-fr-light.png) · [Dark](screens/trips-fr-dark.png) | [Light](screens/trips-en-light.png) · [Dark](screens/trips-en-dark.png) | [Light](screens/trips-ar-light.png) · [Dark](screens/trips-ar-dark.png) |
| Journey | [Light](screens/journey-fr-light.png) · [Dark](screens/journey-fr-dark.png) | [Light](screens/journey-en-light.png) · [Dark](screens/journey-en-dark.png) | [Light](screens/journey-ar-light.png) · [Dark](screens/journey-ar-dark.png) |
| Journey with bookings | [Light](screens/active-fr-light.png) · [Dark](screens/active-fr-dark.png) | [Light](screens/active-en-light.png) · [Dark](screens/active-en-dark.png) | [Light](screens/active-ar-light.png) · [Dark](screens/active-ar-dark.png) |
| Trip details | [Light](screens/trip-info-fr-light.png) · [Dark](screens/trip-info-fr-dark.png) | [Light](screens/trip-info-en-light.png) · [Dark](screens/trip-info-en-dark.png) | [Light](screens/trip-info-ar-light.png) · [Dark](screens/trip-info-ar-dark.png) |
| Parcel exceptions | [Light](screens/exceptions-fr-light.png) · [Dark](screens/exceptions-fr-dark.png) | [Light](screens/exceptions-en-light.png) · [Dark](screens/exceptions-en-dark.png) | [Light](screens/exceptions-ar-light.png) · [Dark](screens/exceptions-ar-dark.png) |

### Profiles

| Screen | French | English | Arabic |
|---|---|---|---|
| Profile | [Light](screens/profile-fr-light.png) · [Dark](screens/profile-fr-dark.png) | [Light](screens/profile-en-light.png) · [Dark](screens/profile-en-dark.png) | [Light](screens/profile-ar-light.png) · [Dark](screens/profile-ar-dark.png) |
| Public profile | [Light](screens/public-fr-light.png) · [Dark](screens/public-fr-dark.png) | [Light](screens/public-en-light.png) · [Dark](screens/public-en-dark.png) | [Light](screens/public-ar-light.png) · [Dark](screens/public-ar-dark.png) |
| Profile switched off | [Light](screens/private-fr-light.png) · [Dark](screens/private-fr-dark.png) | [Light](screens/private-en-light.png) · [Dark](screens/private-en-dark.png) | [Light](screens/private-ar-light.png) · [Dark](screens/private-ar-dark.png) |
| Another member | [Light](screens/person-fr-light.png) · [Dark](screens/person-fr-dark.png) | [Light](screens/person-en-light.png) · [Dark](screens/person-en-dark.png) | [Light](screens/person-ar-light.png) · [Dark](screens/person-ar-dark.png) |
| Profile with setup due | [Light](screens/setup-fr-light.png) · [Dark](screens/setup-fr-dark.png) | [Light](screens/setup-en-light.png) · [Dark](screens/setup-en-dark.png) | [Light](screens/setup-ar-light.png) · [Dark](screens/setup-ar-dark.png) |

### Find a match

| Screen | French | English | Arabic |
|---|---|---|---|
| Find parcels | [Light](screens/browse-fr-light.png) · [Dark](screens/browse-fr-dark.png) | [Light](screens/browse-en-light.png) · [Dark](screens/browse-en-dark.png) | [Light](screens/browse-ar-light.png) · [Dark](screens/browse-ar-dark.png) |
| Find travelers | [Light](screens/travelers-fr-light.png) · [Dark](screens/travelers-fr-dark.png) | [Light](screens/travelers-en-light.png) · [Dark](screens/travelers-en-dark.png) | [Light](screens/travelers-ar-light.png) · [Dark](screens/travelers-ar-dark.png) |
| Posted parcel | [Light](screens/request-fr-light.png) · [Dark](screens/request-fr-dark.png) | [Light](screens/request-en-light.png) · [Dark](screens/request-en-dark.png) | [Light](screens/request-ar-light.png) · [Dark](screens/request-ar-dark.png) |
| Request to carry | [Light](screens/offer-fr-light.png) · [Dark](screens/offer-fr-dark.png) | [Light](screens/offer-en-light.png) · [Dark](screens/offer-en-dark.png) | [Light](screens/offer-ar-light.png) · [Dark](screens/offer-ar-dark.png) |
| Missed deadline | [Light](screens/deadline-fr-light.png) · [Dark](screens/deadline-fr-dark.png) | [Light](screens/deadline-en-light.png) · [Dark](screens/deadline-en-dark.png) | [Light](screens/deadline-ar-light.png) · [Dark](screens/deadline-ar-dark.png) |
| No matching parcels | [Light](screens/empty-fr-light.png) · [Dark](screens/empty-fr-dark.png) | [Light](screens/empty-en-light.png) · [Dark](screens/empty-en-dark.png) | [Light](screens/empty-ar-light.png) · [Dark](screens/empty-ar-dark.png) |
| Route alerts | [Light](screens/alerts-fr-light.png) · [Dark](screens/alerts-fr-dark.png) | [Light](screens/alerts-en-light.png) · [Dark](screens/alerts-en-dark.png) | [Light](screens/alerts-ar-light.png) · [Dark](screens/alerts-ar-dark.png) |

### Proof & payment

| Screen | French | English | Arabic |
|---|---|---|---|
| Flight proof | [Light](screens/proof-fr-light.png) · [Dark](screens/proof-fr-dark.png) | [Light](screens/proof-en-light.png) · [Dark](screens/proof-en-dark.png) | [Light](screens/proof-ar-light.png) · [Dark](screens/proof-ar-dark.png) |
| Pay to publish | [Light](screens/payment-fr-light.png) · [Dark](screens/payment-fr-dark.png) | [Light](screens/payment-en-light.png) · [Dark](screens/payment-en-dark.png) | [Light](screens/payment-ar-light.png) · [Dark](screens/payment-ar-dark.png) |
| Recipient | [Light](screens/recipient-fr-light.png) · [Dark](screens/recipient-fr-dark.png) | [Light](screens/recipient-en-light.png) · [Dark](screens/recipient-en-dark.png) | [Light](screens/recipient-ar-light.png) · [Dark](screens/recipient-ar-dark.png) |

### Handover & help

| Screen | French | English | Arabic |
|---|---|---|---|
| Ready for pickup | [Light](screens/deal-fr-light.png) · [Dark](screens/deal-fr-dark.png) | [Light](screens/deal-en-light.png) · [Dark](screens/deal-en-dark.png) | [Light](screens/deal-ar-light.png) · [Dark](screens/deal-ar-dark.png) |
| Confirm collection | [Light](screens/pickup-fr-light.png) · [Dark](screens/pickup-fr-dark.png) | [Light](screens/pickup-en-light.png) · [Dark](screens/pickup-en-dark.png) | [Light](screens/pickup-ar-light.png) · [Dark](screens/pickup-ar-dark.png) |
| Delivery code locked | [Light](screens/locked-fr-light.png) · [Dark](screens/locked-fr-dark.png) | [Light](screens/locked-en-light.png) · [Dark](screens/locked-en-dark.png) | [Light](screens/locked-ar-light.png) · [Dark](screens/locked-ar-dark.png) |
| Dispute | [Light](screens/dispute-fr-light.png) · [Dark](screens/dispute-fr-dark.png) | [Light](screens/dispute-en-light.png) · [Dark](screens/dispute-en-dark.png) | [Light](screens/dispute-ar-light.png) · [Dark](screens/dispute-ar-dark.png) |

### Account & money

| Screen | French | English | Arabic |
|---|---|---|---|
| Create account | [Light](screens/signup-fr-light.png) · [Dark](screens/signup-fr-dark.png) | [Light](screens/signup-en-light.png) · [Dark](screens/signup-en-dark.png) | [Light](screens/signup-ar-light.png) · [Dark](screens/signup-ar-dark.png) |
| Identity check | [Light](screens/identity-fr-light.png) · [Dark](screens/identity-fr-dark.png) | [Light](screens/identity-en-light.png) · [Dark](screens/identity-en-dark.png) | [Light](screens/identity-ar-light.png) · [Dark](screens/identity-ar-dark.png) |
| Earnings | [Light](screens/earnings-fr-light.png) · [Dark](screens/earnings-fr-dark.png) | [Light](screens/earnings-en-light.png) · [Dark](screens/earnings-en-dark.png) | [Light](screens/earnings-ar-light.png) · [Dark](screens/earnings-ar-dark.png) |
| Payout methods | [Light](screens/payouts-fr-light.png) · [Dark](screens/payouts-fr-dark.png) | [Light](screens/payouts-en-light.png) · [Dark](screens/payouts-en-dark.png) | [Light](screens/payouts-ar-light.png) · [Dark](screens/payouts-ar-dark.png) |

### Messages

| Screen | French | English | Arabic |
|---|---|---|---|
| Messages | [Light](screens/messages-fr-light.png) · [Dark](screens/messages-fr-dark.png) | [Light](screens/messages-en-light.png) · [Dark](screens/messages-en-dark.png) | [Light](screens/messages-ar-light.png) · [Dark](screens/messages-ar-dark.png) |
| Conversation | [Light](screens/chat-fr-light.png) · [Dark](screens/chat-fr-dark.png) | [Light](screens/chat-en-light.png) · [Dark](screens/chat-en-dark.png) | [Light](screens/chat-ar-light.png) · [Dark](screens/chat-ar-dark.png) |
| Notifications | [Light](screens/notices-fr-light.png) · [Dark](screens/notices-fr-dark.png) | [Light](screens/notices-en-light.png) · [Dark](screens/notices-en-dark.png) | [Light](screens/notices-ar-light.png) · [Dark](screens/notices-ar-dark.png) |

### Earlier forms

| Screen | French | English | Arabic |
|---|---|---|---|
| Parcel contents | [Light](screens/products-fr-light.png) · [Dark](screens/products-fr-dark.png) | [Light](screens/products-en-light.png) · [Dark](screens/products-en-dark.png) | [Light](screens/products-ar-light.png) · [Dark](screens/products-ar-dark.png) |
| Pickup and deadline | [Light](screens/send-fr-light.png) · [Dark](screens/send-fr-dark.png) | [Light](screens/send-en-light.png) · [Dark](screens/send-en-dark.png) | [Light](screens/send-ar-light.png) · [Dark](screens/send-ar-dark.png) |
| Trip leg | [Light](screens/create-fr-light.png) · [Dark](screens/create-fr-dark.png) | [Light](screens/create-en-light.png) · [Dark](screens/create-en-dark.png) | [Light](screens/create-ar-light.png) · [Dark](screens/create-ar-dark.png) |
| Connecting drive | [Light](screens/drive-fr-light.png) · [Dark](screens/drive-fr-dark.png) | [Light](screens/drive-en-light.png) · [Dark](screens/drive-en-dark.png) | [Light](screens/drive-ar-light.png) · [Dark](screens/drive-ar-dark.png) |
