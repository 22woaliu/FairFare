# FairFare Setup

FairFare serves **Khulna District only** and **CNG and Rickshaw only**.

## Firebase

1. Add `https://github.com/firebase/firebase-ios-sdk` (SPM) with **FirebaseCore**, **FirebaseAuth**, **FirebaseFirestore**.
2. Register the iOS app with bundle ID `com.woaliuhasan.fairfare` and place its `GoogleService-Info.plist` in the FairFare target.
3. Enable **Authentication > Email/Password** and create a Firestore database.
4. Deploy the rules: `firebase deploy --only firestore:rules`.
5. Delete the old `vehicles/bike` document if it exists.

## Fallback rates (`vehicles/{cng|rickshaw}`)

Fields: `name` (String), `baseFare`, `perKm`, `minimumFare`, `uncertaintyPercentage` (fraction, 0.15 = 15%) (Number), `ratesVerified`, `isActive` (Boolean).
Rates are unverified until checked against local research. Results show a warning while `ratesVerified` is false.

## Route references (`routeFares`)

Admin-entered, exact direction only. Owner reference records (fill coordinates from MapKit results, never guess):

| pickupLocation | destinationLocation | vehicleType | minimumFare | maximumFare |
|---|---|---|---:|---:|
| `fulbarigate khulna` | `kuet medical center khulna` | `rickshaw` | 20 | 20 |
| `fulbarigate khulna` | `shibbari khulna` | `cng` | 175 | 175 |

Fields: `pickupLocation`, `destinationLocation` (normalized: lowercase, punctuation removed, `bangladesh`/`district`/`division` removed), `pickupLatitude`, `pickupLongitude`, `destinationLatitude`, `destinationLongitude`, `vehicleType` (`cng` or `rickshaw`), `minimumFare`, `maximumFare`, `isActive`, `createdAt`, `updatedAt` (Timestamp). Coordinates must be within 500 m of the selected points or the record is ignored.

## Admin claims

Only trusted Admin SDK code may grant access:

```javascript
await admin.auth().setCustomUserClaims(uid, { admin: true });
```

Admins manage `routeFares`, `vehicles`, and review `fareSubmissions`. Users may only read active route fares, write their own history, and submit `pending` fare observations.

## Routing and data attribution

- Pickup and destination coordinates are sent to the public Valhalla router (`valhalla1.openstreetmap.de`): `auto` for CNG and `bicycle` for Rickshaw. It is best-effort, rate-limited, and has no availability guarantee. Use a service you operate for production.
- Khulna boundary: geoBoundaries v6 ADM2 (CC BY 3.0 IGO), `FairFare/Resources/khulna_district_boundary.geojson`.
- Route data: © OpenStreetMap contributors (ODbL).
