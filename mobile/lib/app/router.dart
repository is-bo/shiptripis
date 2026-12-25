/// The route table.
///
/// ## Shape
///
/// Four tabs — Home, My parcels, My trips, Messages — live inside a
/// [StatefulShellRoute.indexedStack], so each keeps its own navigation stack
/// and its own scroll position, and switching tabs costs no refetch. Profile
/// is a pushed top-level route, opened from the avatar in every tab header.
///
/// **Notifications are not a tab.** They hang off the header bell, as a
/// full-screen route pushed above the shell. A notification inbox is something
/// a user visits occasionally and leaves; giving it a quarter of the
/// permanent navigation would cost the same space every screen, forever, to
/// serve a rare trip.
///
/// Everything that is a *task* rather than a *place* — creating a request,
/// paying, entering a handover code, opening a dispute — is pushed onto the
/// root navigator and therefore covers the bar. That is deliberate: a screen
/// with one job should not offer three ways to abandon it, and the task
/// screens are exactly the ones where a stray tab tap loses work.
///
/// ## Guarding
///
/// One redirect, driven by [SessionState]. It answers four questions and no
/// more: are we still restoring, is there a session, has the member accepted
/// the Terms ([TermsScreen]), and is this a place a guest may look at
/// ([isPublicLocation]). Per-screen auth checks are not used — they scatter
/// the rule and always miss a case. What a guest may look at but not *do* is
/// asked at the action, by `ensureAccount`.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/session/session.dart';
import '../design/tokens.dart';
import '../domain/canonical_place.dart';
import '../domain/progress.dart';
import '../domain/public_discovery.dart';
import '../domain/reviews.dart';
import '../features/auth/account_gate.dart';
import '../features/auth/account_name_screen.dart';
import '../features/auth/forgot_password_screen.dart';
import '../features/auth/sign_in_screen.dart';
import '../features/auth/sign_up_screen.dart';
import '../features/auth/terms_screen.dart';
import '../features/auth/verify_email_screen.dart';
import '../features/chat/chat_list_screen.dart';
import '../features/chat/chat_thread_screen.dart';
import '../features/support/support_chat_screen.dart';
import '../features/update/app_update_screens.dart';
import '../features/deals/cancel_screen.dart';
import '../features/deals/deal_screen.dart';
import '../features/deals/delivery_screen.dart';
import '../features/deals/payment_screen.dart';
import '../features/deals/pickup_screen.dart';
import '../features/deals/rate_screen.dart';
import '../features/deals/recipient_screen.dart';
import '../features/deals/schedule_change_answer_screen.dart';
import '../features/discovery/alerts_screen.dart';
import '../features/discovery/browse_screens.dart';
import '../features/discovery/person_screen.dart';
import '../features/discovery/public_profile_screen.dart';
import '../features/disputes/dispute_detail_screen.dart';
import '../features/disputes/dispute_open_screen.dart';
import '../features/guest/guest_pay_screen.dart';
import '../features/home/home_screen.dart';
import '../features/journeys/change_times_screen.dart';
import '../features/journeys/journey_create_screen.dart';
import '../features/journeys/journey_detail_screen.dart';
import '../features/journeys/journey_edit_screen.dart';
import '../features/journeys/leg_proof_screen.dart';
import '../features/journeys/trip_requests_page.dart';
import '../features/kyc/kyc_screen.dart';
import '../features/location/canonical_place_picker_screen.dart';
import '../features/notifications/notifications_screen.dart';
import '../features/offers/negotiation_screen.dart';
import '../features/parcels/my_parcels_screen.dart';
import '../features/onboarding/benefits_screen.dart';
import '../features/profile/appearance_screen.dart';
import '../features/profile/blocked_people_screen.dart';
import '../features/profile/delete_account_screen.dart';
import '../features/profile/dzd_setup_screen.dart';
import '../features/profile/eur_manual_setup_screen.dart';
import '../features/profile/currency_screen.dart';
import '../features/profile/language_screen.dart';
import '../features/profile/notification_settings_screen.dart';
import '../features/profile/payout_detail_screen.dart';
import '../features/profile/payout_methods_screen.dart';
import '../domain/payout.dart';
import '../features/profile/payouts_screen.dart';
import '../features/profile/profile_screen.dart';
import '../features/profile/ratings_screen.dart';
import '../features/reviews/reviews_screen.dart';
import '../features/requests/boost_screen.dart';
import '../features/requests/posting_payment_screen.dart';
import '../features/requests/discovery_screen.dart';
import '../features/requests/request_create_screen.dart';
import '../features/requests/request_detail_screen.dart';
import '../features/trips/my_trips_screen.dart';
import '../features/shell/app_shell.dart';
import '../features/splash/splash_screen.dart';
import 'route_transition_tracker.dart';

/// Route names. Screens navigate by name so a path change is a one-line edit
/// here rather than a search across thirty files.
abstract final class Routes {
  static const splash = 'splash';
  static const howItWorks = 'how-it-works';
  static const accountGate = 'account-gate';
  static const signIn = 'sign-in';
  static const signUp = 'sign-up';
  static const forgotPassword = 'forgot-password';
  static const verifyEmail = 'verify-email';
  static const accountName = 'account-name';
  static const terms = 'terms';

  static const home = 'home';
  static const parcels = 'parcels';
  static const trips = 'trips';
  static const chat = 'chat';
  static const profile = 'profile';

  static const notifications = 'notifications';

  static const browseTrips = 'browse-trips';
  static const browseRequests = 'browse-requests';
  static const browsePeople = 'browse-people';
  static const person = 'person';
  static const reviewsPerson = 'reviews-person';
  static const reviewsTrip = 'reviews-trip';

  static const requestCreate = 'request-create';
  static const requestDetail = 'request-detail';
  static const requestPayment = 'request-payment';
  static const requestDiscovery = 'request-discovery';
  static const requestBoost = 'request-boost';

  static const journeyCreate = 'journey-create';
  static const journeyDetail = 'journey-detail';
  static const journeyEdit = 'journey-edit';
  static const legProof = 'leg-proof';
  static const journeyChangeTimes = 'journey-change-times';
  static const journeyRequests = 'journey-requests';

  static const negotiation = 'negotiation';

  static const deal = 'deal';
  static const dealPayment = 'deal-payment';
  static const dealRecipient = 'deal-recipient';
  static const dealPickup = 'deal-pickup';
  static const dealDelivery = 'deal-delivery';
  static const dealCancel = 'deal-cancel';
  static const dealRate = 'deal-rate';
  static const dealScheduleChange = 'deal-schedule-change';

  static const disputeOpen = 'dispute-open';
  static const disputeDetail = 'dispute-detail';

  static const chatThread = 'chat-thread';
  static const supportChat = 'support-chat';

  static const kyc = 'kyc';
  static const locationPicker = 'location-picker';
  static const guestPay = 'guest-pay';

  static const profileLanguage = 'profile-language';
  static const profileNotifications = 'profile-notifications';
  static const profileCurrency = 'profile-currency';
  static const profileAppearance = 'profile-appearance';
  static const profileBlocked = 'profile-blocked';
  static const profileDeleteAccount = 'profile-delete-account';
  static const profileRatings = 'profile-ratings';
  static const profilePublic = 'profile-public';
  static const profileAlerts = 'profile-alerts';
  static const profilePayouts = 'profile-payouts';
  static const profilePayoutMethods = 'profile-payout-methods';
  static const dzdProfileSetup = 'dzd-profile-setup';
  static const eurManualProfileSetup = 'eur-manual-profile-setup';
  static const payoutDetail = 'payout-detail';
}

/// The places a guest may be. An entry ending in `/` is that whole subtree;
/// any other entry is that one location.
///
/// The four tabs are here because each has a guest state (My parcels, My trips
/// and Messages explain themselves). Profile offers the way in. The guest payment
/// link is the other interesting one: somebody's relative in Algiers opens
/// it from a message, has no account, and must be able to pay.
const _publicLocations = <String>[
  '/home',
  '/parcels',
  '/trips',
  '/chat',
  '/profile',
  '/profile/language',
  '/profile/currency',
  '/profile/appearance',
  '/profile/notifications',
  '/how-it-works',
  '/location/pick',
  '/discover/',
  '/reviews/',
  '/auth/',
  '/guest/pay/',
];

/// Whether a signed-out person may open [path], a location without its
/// query.
bool isPublicLocation(String path) => _publicLocations.any(
  (entry) => entry.endsWith('/') ? path.startsWith(entry) : path == entry,
);

/// Whether [location] is a place in this app to return to after signing in:
/// a path of its own, never another host, the auth screens or the splash.
bool isSafePostLoginLocation(String? location) {
  if (location == null ||
      !location.startsWith('/') ||
      location.startsWith('//') ||
      location.contains(r'\') ||
      location.startsWith('/auth/') ||
      location == '/splash') {
    return false;
  }
  final uri = Uri.tryParse(location);
  return uri != null && !uri.hasScheme && uri.host.isEmpty;
}

/// Sign-in, as an account flow, that returns to [next] once it succeeds: it
/// closes itself and opens [next] above the screen beneath it, or in its
/// place when it is the whole stack.
String _signInFor(String next) => Uri(
  path: '/auth/sign-in',
  queryParameters: {'continue': '1', 'next': next},
).toString();

/// Where the router sends a person in [session] who asks for [uri], or null
/// to let them stay.
String? _redirectFor(SessionState session, Uri uri) {
  final location = uri.path;

  // Restoring: hold on the splash rather than flashing a sign-in screen at a
  // user who is already signed in, until the stored record has been read.
  if (session is SessionRestoring) {
    return location == '/splash' ? null : '/splash';
  }

  // Signed out is a guest. Home is the front page, and a place only a member
  // can see asks them to sign in, as an account flow, which then opens it:
  // above the screen they were on, or in place of the sign-in when a link
  // brought them straight there.
  if (session is SessionSignedOut) {
    if (location == '/splash') return '/home';
    if (isPublicLocation(location)) return null;
    return _signInFor(uri.toString());
  }

  // Signed in. The auth screens and the splash are no longer valid places to
  // be — but the guest payment link stays reachable, because a signed-in user
  // can perfectly well be paying somebody else's obligation. The one auth
  // screens a signed-in person needs: confirming their own email, from
  // sign-up, from Profile, or when posting is refused; and naming an account
  // a social sign-in left without a name. And the account flow closes itself
  // once it succeeds, so the action that opened it goes ahead on the screen
  // underneath; reached by a member, it closes as it opens
  // ([AccountFlowScreen]).
  if (location == '/auth/verify-email' || location == '/auth/name') {
    return null;
  }
  // A member who has not accepted the Terms is held on `/auth/terms` from
  // anywhere else, except the guest payment link, which they may pay. Once
  // accepted this rule stops applying, so the auth branch below sends them on
  // to `next`, or Home.
  if (session is SessionSignedIn && !session.account.termsAccepted) {
    if (location == '/auth/terms' || location.startsWith('/guest/pay/')) {
      return null;
    }
    final next = isSafePostLoginLocation(uri.toString())
        ? uri.toString()
        : null;
    return Uri(
      path: '/auth/terms',
      queryParameters: {'next': ?next},
    ).toString();
  }
  if (isAccountFlowLocation(uri)) return null;
  if (location == '/splash' || location.startsWith('/auth/')) {
    final next = uri.queryParameters['next'];
    if (isSafePostLoginLocation(next)) return next;
    return '/home';
  }
  return null;
}

/// One router per member's container, with its own navigator key: nothing
/// of one tree's navigation is in the next (rule S-4).
final routerProvider = Provider<GoRouter>((ref) {
  final rootNavigatorKey = GlobalKey<NavigatorState>(debugLabel: 'root');
  late final GoRouter router;
  ref.onDispose(() => router.dispose());
  // go_router needs a Listenable, Riverpod speaks in providers. One notifier,
  // bumped when a session change moves the person, bridges them without the
  // router itself being rebuilt from scratch on every auth event.
  final refresh = ValueNotifier<int>(0);
  ref.onDispose(refresh.dispose);
  ref.listen(sessionProvider, (previous, next) {
    // Only when the redirect now answers differently. A refresh rebuilds the
    // stack from what the router last reported, and every screen pushed on it
    // comes back as a new route whose result nobody awaits: the account
    // moment, which signs a guest in under the screen they asked from, would
    // never hear that it closed.
    final base = router.routerDelegate.currentConfiguration;
    if (base.isEmpty || _redirectFor(next, base.uri) != null) {
      refresh.value++;
    }
  });

  return router = GoRouter(
    navigatorKey: rootNavigatorKey,
    initialLocation: '/splash',
    refreshListenable: refresh,
    observers: [ref.read(routeTransitionTrackerProvider)],
    debugLogDiagnostics: false,
    redirect: (context, state) =>
        _redirectFor(ref.read(sessionProvider), state.uri),

    routes: [
      GoRoute(
        path: '/splash',
        name: Routes.splash,
        builder: (context, state) => const SplashScreen(),
      ),
      // The three-chapter story, opened from guest Home and guest Profile.
      GoRoute(
        path: '/how-it-works',
        name: Routes.howItWorks,
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) => const BenefitsScreen(),
      ),

      // ---- Auth ----
      // Each account-flow screen is wrapped in [AccountFlowScreen], which ends
      // the flow at once for someone who reaches it already signed in.
      GoRoute(
        path: '/auth/continue',
        name: Routes.accountGate,
        builder: (context, state) => AccountFlowScreen(
          flow: AccountFlow.of(state),
          child: AccountGateScreen(
            reason: AccountReason.parse(state.uri.queryParameters['reason']),
          ),
        ),
      ),
      GoRoute(
        path: '/auth/sign-in',
        name: Routes.signIn,
        builder: (context, state) {
          final flow = AccountFlow.of(state);
          return AccountFlowScreen(
            flow: flow,
            child: SignInScreen(flow: flow),
          );
        },
      ),
      GoRoute(
        path: '/auth/sign-up',
        name: Routes.signUp,
        builder: (context, state) {
          final flow = AccountFlow.of(state);
          return AccountFlowScreen(
            flow: flow,
            child: SignUpScreen(flow: flow),
          );
        },
      ),
      GoRoute(
        path: '/auth/forgot',
        name: Routes.forgotPassword,
        builder: (context, state) {
          final flow = AccountFlow.of(state);
          return AccountFlowScreen(
            flow: flow,
            child: ForgotPasswordScreen(
              initialEmail: state.uri.queryParameters['email'],
              flow: flow,
            ),
          );
        },
      ),
      GoRoute(
        path: '/auth/verify-email',
        name: Routes.verifyEmail,
        builder: (context, state) => VerifyEmailScreen(
          email: state.uri.queryParameters['email'] ?? '',
          flow: AccountFlow.of(state),
        ),
      ),
      GoRoute(
        path: '/auth/name',
        name: Routes.accountName,
        builder: (context, state) =>
            AccountNameScreen(flow: AccountFlow.of(state)),
      ),
      // Not an account-flow screen: it must not close itself for a signed-in
      // member, because that member is exactly who it is for.
      GoRoute(
        path: '/auth/terms',
        name: Routes.terms,
        builder: (context, state) => const TermsScreen(),
      ),

      // ---- Guest payment: anonymous, outside the shell ----
      GoRoute(
        path: '/guest/pay/:token',
        name: Routes.guestPay,
        builder: (context, state) =>
            GuestPayScreen(token: state.pathParameters['token']!),
      ),

      // ---- The four tabs ----
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) =>
            AppShell(navigationShell: navigationShell),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/home',
                name: Routes.home,
                builder: (context, state) =>
                    const AccountScope(child: UpdateOffer(child: HomeScreen())),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/parcels',
                name: Routes.parcels,
                builder: (context, state) =>
                    const AccountScope(child: MyParcelsScreen()),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/trips',
                name: Routes.trips,
                builder: (context, state) =>
                    const AccountScope(child: MyTripsScreen()),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/chat',
                name: Routes.chat,
                builder: (context, state) =>
                    const AccountScope(child: ChatListScreen()),
              ),
            ],
          ),
        ],
      ),

      // ---- Above the shell ----
      GoRoute(
        path: '/profile',
        name: Routes.profile,
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) => const AccountScope(child: ProfileScreen()),
      ),
      GoRoute(
        path: '/notifications',
        name: Routes.notifications,
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) => const NotificationsScreen(),
      ),

      // ---- Discovery ----
      GoRoute(
        path: '/discover/trips',
        name: Routes.browseTrips,
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) => BrowseTripsScreen(
          corridor: _corridor(state),
          alertId: int.tryParse(state.uri.queryParameters['alert'] ?? ''),
          focusJourneyId: int.tryParse(
            state.uri.queryParameters['focus'] ?? '',
          ),
        ),
      ),
      GoRoute(
        path: '/discover/requests',
        name: Routes.browseRequests,
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) => BrowseRequestsScreen(
          corridor: _corridor(state),
          alertId: int.tryParse(state.uri.queryParameters['alert'] ?? ''),
          focusRequestId: int.tryParse(
            state.uri.queryParameters['focus'] ?? '',
          ),
          carryJourneyId: int.tryParse(
            state.uri.queryParameters['journey'] ?? '',
          ),
        ),
      ),
      GoRoute(
        path: '/discover/people',
        name: Routes.browsePeople,
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) => const BrowsePeopleScreen(),
        routes: [
          GoRoute(
            path: ':id',
            name: Routes.person,
            parentNavigatorKey: rootNavigatorKey,
            builder: (context, state) =>
                PersonScreen(profileId: state.pathParameters['id'] ?? ''),
          ),
        ],
      ),

      GoRoute(
        path: '/reviews/person/:id',
        name: Routes.reviewsPerson,
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) => ReviewsScreen(
          subject: PersonReviews(state.pathParameters['id'] ?? ''),
        ),
      ),
      GoRoute(
        path: '/reviews/trip/:id',
        name: Routes.reviewsTrip,
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) => ReviewsScreen(
          subject: TripReviews(
            _id(state, 'id'),
            // Only Find Travelers passes the sender's own open request.
            requestId: int.tryParse(state.uri.queryParameters['request'] ?? ''),
          ),
        ),
      ),

      GoRoute(
        path: _requestFormPath,
        name: Routes.requestCreate,
        parentNavigatorKey: rootNavigatorKey,
        pageBuilder: (context, state) {
          // Raw links can bypass openRequestCreate. Never mount another
          // editor, even for one frame, because it would take the draft.
          final original = _requestForm(router);
          if (original != null && original.pageKey != state.pageKey) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              final matches =
                  router.routerDelegate.currentConfiguration.matches;
              if (matches.isNotEmpty && matches.last.pageKey == state.pageKey) {
                final incoming = state.extra;
                _returnToRequestForm(
                  router,
                  incoming is RequestRoutePrefill ? incoming : null,
                );
              }
            });
            return CustomTransitionPage<void>(
              key: state.pageKey,
              opaque: false,
              transitionDuration: Duration.zero,
              reverseTransitionDuration: Duration.zero,
              transitionsBuilder: (_, _, _, child) => child,
              child: const SizedBox.shrink(),
            );
          }
          final prefill = state.extra;
          return MaterialPage<void>(
            key: state.pageKey,
            name: state.name,
            restorationId: state.pageKey.value,
            child: RequestCreateScreen(
              key: GlobalObjectKey<RequestCreateScreenState>(state.pageKey),
              prefill: prefill is RequestRoutePrefill ? prefill : null,
            ),
          );
        },
      ),
      GoRoute(
        path: '/requests/:id',
        name: Routes.requestDetail,
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) =>
            RequestDetailScreen(requestId: _id(state, 'id')),
        routes: [
          GoRoute(
            path: 'payment',
            name: Routes.requestPayment,
            parentNavigatorKey: rootNavigatorKey,
            builder: (context, state) =>
                PostingPaymentScreen(requestId: _id(state, 'id')),
          ),
          GoRoute(
            path: 'discovery',
            name: Routes.requestDiscovery,
            parentNavigatorKey: rootNavigatorKey,
            builder: (context, state) => DiscoveryScreen(
              requestId: _id(state, 'id'),
              // A trip chosen in Browse, or named by an "I can carry this"
              // notification. Opens that trip's card once the list has it.
              focusJourneyId: int.tryParse(
                state.uri.queryParameters['journey'] ?? '',
              ),
            ),
          ),
          GoRoute(
            path: 'boost',
            name: Routes.requestBoost,
            parentNavigatorKey: rootNavigatorKey,
            builder: (context, state) =>
                BoostScreen(requestId: _id(state, 'id')),
          ),
        ],
      ),

      GoRoute(
        path: '/journeys/new',
        name: Routes.journeyCreate,
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) => const JourneyCreateScreen(),
      ),
      GoRoute(
        path: '/journeys/:id',
        name: Routes.journeyDetail,
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) => JourneyDetailScreen(
          journeyId: _id(state, 'id'),
          // A reminder names the step it asks about, and its "I'm running
          // late" button asks for the delay sheet.
          askLegId: int.tryParse(state.uri.queryParameters['leg'] ?? ''),
          askKind: ProgressKind.parse(state.uri.queryParameters['ask']),
          askLate: state.uri.queryParameters['late'] == '1',
        ),
        routes: [
          GoRoute(
            path: 'edit',
            name: Routes.journeyEdit,
            parentNavigatorKey: rootNavigatorKey,
            builder: (context, state) =>
                JourneyEditScreen(journeyId: _id(state, 'id')),
          ),
          GoRoute(
            path: 'legs/:legId/proof',
            name: Routes.legProof,
            parentNavigatorKey: rootNavigatorKey,
            builder: (context, state) => LegProofScreen(
              journeyId: _id(state, 'id'),
              legId: _id(state, 'legId'),
            ),
          ),
          GoRoute(
            path: 'change-times',
            name: Routes.journeyChangeTimes,
            parentNavigatorKey: rootNavigatorKey,
            builder: (context, state) =>
                ChangeTimesScreen(journeyId: _id(state, 'id')),
          ),
          GoRoute(
            path: 'requests',
            name: Routes.journeyRequests,
            parentNavigatorKey: rootNavigatorKey,
            builder: (context, state) =>
                TripRequestsPage(journeyId: _id(state, 'id'), live: true),
          ),
        ],
      ),

      GoRoute(
        path: '/matches/:id',
        name: Routes.negotiation,
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) =>
            NegotiationScreen(matchId: _id(state, 'id')),
      ),

      GoRoute(
        path: '/deals/:id',
        name: Routes.deal,
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) => DealScreen(dealId: _id(state, 'id')),
        routes: [
          GoRoute(
            path: 'payment',
            name: Routes.dealPayment,
            parentNavigatorKey: rootNavigatorKey,
            builder: (context, state) =>
                DealPaymentScreen(dealId: _id(state, 'id')),
          ),
          GoRoute(
            path: 'recipient',
            name: Routes.dealRecipient,
            parentNavigatorKey: rootNavigatorKey,
            builder: (context, state) =>
                RecipientScreen(dealId: _id(state, 'id')),
          ),
          GoRoute(
            path: 'pickup',
            name: Routes.dealPickup,
            parentNavigatorKey: rootNavigatorKey,
            builder: (context, state) => PickupScreen(dealId: _id(state, 'id')),
          ),
          GoRoute(
            path: 'delivery',
            name: Routes.dealDelivery,
            parentNavigatorKey: rootNavigatorKey,
            builder: (context, state) =>
                DeliveryScreen(dealId: _id(state, 'id')),
          ),
          GoRoute(
            path: 'cancel',
            name: Routes.dealCancel,
            parentNavigatorKey: rootNavigatorKey,
            builder: (context, state) => CancelScreen(dealId: _id(state, 'id')),
          ),
          GoRoute(
            path: 'schedule-change',
            name: Routes.dealScheduleChange,
            parentNavigatorKey: rootNavigatorKey,
            builder: (context, state) =>
                ScheduleChangeAnswerScreen(dealId: _id(state, 'id')),
          ),
          GoRoute(
            path: 'rate',
            name: Routes.dealRate,
            parentNavigatorKey: rootNavigatorKey,
            builder: (context, state) => RateScreen(
              dealId: _id(state, 'id'),
              score: int.tryParse(state.uri.queryParameters['score'] ?? ''),
            ),
          ),
          GoRoute(
            path: 'dispute',
            name: Routes.disputeOpen,
            parentNavigatorKey: rootNavigatorKey,
            builder: (context, state) =>
                DisputeOpenScreen(dealId: _id(state, 'id')),
          ),
        ],
      ),

      GoRoute(
        path: '/disputes/:id',
        name: Routes.disputeDetail,
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) =>
            DisputeDetailScreen(disputeId: _id(state, 'id')),
      ),

      // The conversation is full-screen. A chat composer plus a keyboard plus
      // a navigation bar is three fixed strips at the bottom of a small
      // phone, and the tab bar is the one that earns its place least while
      // somebody is typing.
      GoRoute(
        path: '/chat/thread/:matchId',
        name: Routes.chatThread,
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) => ChatThreadScreen(
          matchId: _id(state, 'matchId'),
          dealId: int.tryParse(state.uri.queryParameters['dealId'] ?? ''),
        ),
      ),
      GoRoute(
        path: '/chat/support',
        name: Routes.supportChat,
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) => SupportChatScreen(
          dealId: int.tryParse(state.uri.queryParameters['dealId'] ?? ''),
        ),
      ),

      GoRoute(
        path: '/kyc',
        name: Routes.kyc,
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) => const KycScreen(),
      ),
      GoRoute(
        path: '/location/pick',
        name: Routes.locationPicker,
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) {
          final extra = state.extra;
          final args = extra is LocationPickerArgs
              ? extra
              : LocationPickerArgs(
                  current: extra is CanonicalPlace ? extra : null,
                );
          return CanonicalPlacePickerScreen(
            title: state.uri.queryParameters['title'],
            airportOnly: state.uri.queryParameters['airportOnly'] == 'true',
            current: args.current,
            airportsFor: args.airportsFor,
          );
        },
      ),
      GoRoute(
        path: '/profile/language',
        name: Routes.profileLanguage,
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) => const LanguageScreen(),
      ),
      GoRoute(
        path: '/profile/notifications',
        name: Routes.profileNotifications,
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) => const NotificationSettingsScreen(),
      ),
      GoRoute(
        path: '/profile/currency',
        name: Routes.profileCurrency,
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) => const CurrencyScreen(),
      ),
      GoRoute(
        path: '/profile/appearance',
        name: Routes.profileAppearance,
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) => const AppearanceScreen(),
      ),
      GoRoute(
        path: '/profile/blocked',
        name: Routes.profileBlocked,
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) => const BlockedPeopleScreen(),
      ),
      GoRoute(
        path: '/profile/delete-account',
        name: Routes.profileDeleteAccount,
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) => const DeleteAccountScreen(),
      ),
      GoRoute(
        path: '/profile/public',
        name: Routes.profilePublic,
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) => const PublicProfileScreen(),
      ),
      GoRoute(
        path: '/profile/alerts',
        name: Routes.profileAlerts,
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) => const AlertsScreen(),
      ),
      GoRoute(
        path: '/profile/ratings',
        name: Routes.profileRatings,
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) => const RatingsScreen(),
      ),
      GoRoute(
        path: '/profile/payouts',
        name: Routes.profilePayouts,
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) => const PayoutsScreen(),
      ),
      GoRoute(
        path: '/profile/payout-methods',
        name: Routes.profilePayoutMethods,
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) => PayoutMethodsScreen(
          focus: PayoutRail.parse(state.uri.queryParameters['rail']),
        ),
        routes: [
          GoRoute(
            path: 'dzd',
            name: Routes.dzdProfileSetup,
            parentNavigatorKey: rootNavigatorKey,
            builder: (context, state) => const DzdSetupScreen(),
          ),
          GoRoute(
            path: 'eur-manual',
            name: Routes.eurManualProfileSetup,
            parentNavigatorKey: rootNavigatorKey,
            builder: (context, state) => const EurManualSetupScreen(),
          ),
        ],
      ),
      GoRoute(
        path: '/payouts/:reference',
        name: Routes.payoutDetail,
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) => PayoutDetailScreen(
          reference: state.pathParameters['reference'] ?? '',
        ),
      ),
    ],

    errorBuilder: (context, state) => const RouteNotFoundScreen(),
  );
});

int _id(GoRouterState state, String key) =>
    int.tryParse(state.pathParameters[key] ?? '') ?? 0;

/// The corridor a Browse link names: an origin and a destination country.
Corridor? _corridor(GoRouterState state) {
  final origin = state.uri.queryParameters['from'];
  final destination = state.uri.queryParameters['to'];
  if (origin == null || destination == null) return null;
  final corridor = Corridor(origin.toUpperCase(), destination.toUpperCase());
  return Corridor.launchCorridors.contains(corridor) ? corridor : null;
}

// ---------------------------------------------------------------------------
// Navigation helpers
// ---------------------------------------------------------------------------

const _requestFormPath = '/requests/new';

RouteMatchBase? _requestForm(GoRouter router) => router
    .routerDelegate
    .currentConfiguration
    .matches
    .where((match) => match.matchedLocation == _requestFormPath)
    .firstOrNull;

void _returnToRequestForm(GoRouter router, RequestRoutePrefill? incoming) {
  final original = _requestForm(router);
  if (original == null) return;
  router.routerDelegate.navigatorKey.currentState?.popUntil(
    (route) => route.settings.name == Routes.requestCreate || route.isFirst,
  );
  // Notify this exact editor after the intervening pages have popped.
  final key = GlobalObjectKey<RequestCreateScreenState>(original.pageKey);
  key.currentState?.offerRoute(incoming);
}

/// Typed navigation, so a caller cannot mistype a route name or forget a
/// parameter.
extension AppNavigation on BuildContext {
  void goHome() => goNamed(Routes.home);
  void goParcels() => goNamed(Routes.parcels);

  void openHowItWorks() => pushNamed(Routes.howItWorks);

  /// Opens the request form, optionally with the route already chosen (a trip
  /// the sender found in Browse). A guest makes an account first, and the
  /// form then opens with the same route, on top of the same screen.
  ///
  /// [tripStops] are the chosen trip's stops, shown on the route step as
  /// one-tap chips so the segment can be adjusted without picking again.
  Future<void> openRequestCreate({
    CanonicalPlace? pickup,
    CanonicalPlace? delivery,
    List<CanonicalPlace> tripStops = const [],
  }) async {
    final router = GoRouter.of(this);
    if (!await ensureAccount(this, AccountReason.postRequest)) return;
    final incoming = pickup == null && delivery == null && tripStops.isEmpty
        ? null
        : RequestRoutePrefill(
            pickup: pickup,
            delivery: delivery,
            tripStops: tripStops,
          );
    if (_requestForm(router) != null) {
      _returnToRequestForm(router, incoming);
      return;
    }
    await router.pushNamed<void>(Routes.requestCreate, extra: incoming);
  }

  void openRequest(int id) =>
      pushNamed(Routes.requestDetail, pathParameters: {'id': '$id'});

  void openPostingPayment(int requestId) =>
      pushNamed(Routes.requestPayment, pathParameters: {'id': '$requestId'});

  /// Find Travelers for one request. [focusJourneyId] puts one trip in focus:
  /// its card opens as soon as the list has it, or the server's reason for
  /// not listing it is shown.
  void openDiscovery(int requestId, {int? focusJourneyId}) => pushNamed(
    Routes.requestDiscovery,
    pathParameters: {'id': '$requestId'},
    queryParameters: {if (focusJourneyId != null) 'journey': '$focusJourneyId'},
  );

  /// Browse trips. [alertId] and [focusJourneyId] come from a route-alert
  /// notification: the alert's own route becomes the filter and the trip that
  /// triggered it opens.
  void openBrowseTrips({
    Corridor? corridor,
    int? alertId,
    int? focusJourneyId,
  }) => pushNamed(
    Routes.browseTrips,
    queryParameters: {
      if (corridor != null) 'from': corridor.originCountry,
      if (corridor != null) 'to': corridor.destinationCountry,
      if (alertId != null) 'alert': '$alertId',
      if (focusJourneyId != null) 'focus': '$focusJourneyId',
    },
  );

  /// [carryJourneyId] is the traveler's own trip named by a "a parcel fits
  /// your trip" alert: the preview of [focusRequestId] offers to carry it on
  /// that trip.
  void openBrowseRequests({
    Corridor? corridor,
    int? alertId,
    int? focusRequestId,
    int? carryJourneyId,
  }) => pushNamed(
    Routes.browseRequests,
    queryParameters: {
      if (corridor != null) 'from': corridor.originCountry,
      if (corridor != null) 'to': corridor.destinationCountry,
      if (alertId != null) 'alert': '$alertId',
      if (focusRequestId != null) 'focus': '$focusRequestId',
      if (carryJourneyId != null) 'journey': '$carryJourneyId',
    },
  );

  void openPerson(String profileId) =>
      pushNamed(Routes.person, pathParameters: {'id': profileId});

  void openPersonReviews(String profileId) =>
      pushNamed(Routes.reviewsPerson, pathParameters: {'id': profileId});

  void openTripReviews(int journeyId, {int? requestId}) => pushNamed(
    Routes.reviewsTrip,
    pathParameters: {'id': '$journeyId'},
    queryParameters: {if (requestId != null) 'request': '$requestId'},
  );

  void openPublicProfile() => pushNamed(Routes.profilePublic);

  void openRouteAlerts() => pushNamed(Routes.profileAlerts);

  void openBoost(int requestId) =>
      pushNamed(Routes.requestBoost, pathParameters: {'id': '$requestId'});

  /// Opens the trip form. A guest makes an account first.
  Future<void> openJourneyCreate() async {
    final router = GoRouter.of(this);
    if (!await ensureAccount(this, AccountReason.postTrip)) return;
    await router.pushNamed<void>(Routes.journeyCreate);
  }

  Future<void> openJourneyEdit(int id) =>
      pushNamed(Routes.journeyEdit, pathParameters: {'id': '$id'});

  /// Opens a trip's dashboard, or returns to it when it is already below this
  /// screen so its scroll position and widget state survive.
  void openJourney(int id) {
    final router = GoRouter.maybeOf(this);
    if (router != null) {
      final target = '/journeys/$id';
      final matches = router.routerDelegate.currentConfiguration.matches;
      if (matches.isNotEmpty && matches.last.matchedLocation == target) return;
      final hasDashboard = matches.any(
        (match) =>
            match.matchedLocation == target &&
            match.route is GoRoute &&
            (match.route as GoRoute).name == Routes.journeyDetail,
      );
      if (hasDashboard) {
        final navigator = Navigator.of(this, rootNavigator: true);
        if (navigator.canPop()) {
          navigator.popUntil(
            (route) =>
                route.settings.name == Routes.journeyDetail &&
                route.settings.arguments is Map &&
                (route.settings.arguments as Map)['id']?.toString() == '$id',
          );
          return;
        }
      }
    }
    pushNamed(Routes.journeyDetail, pathParameters: {'id': '$id'});
  }

  /// Back to the relevant trip after a handover, or to the previous screen
  /// when the deal carries no trip.
  void returnToJourney(int? id) {
    if (id == null) {
      final router = GoRouter.maybeOf(this);
      if (router != null && router.canPop()) router.pop();
      return;
    }
    openJourney(id);
  }

  /// A reminder's destination: the journey, with the question as a sheet.
  void openJourneyQuestion(int id, int legId, ProgressKind kind) => pushNamed(
    Routes.journeyDetail,
    pathParameters: {'id': '$id'},
    queryParameters: {'leg': '$legId', 'ask': kind.wire},
  );

  Future<void> openLegProof(int journeyId, int legId) async {
    await pushNamed(
      Routes.legProof,
      pathParameters: {'id': '$journeyId', 'legId': '$legId'},
    );
  }

  void openNegotiation(int matchId) =>
      pushNamed(Routes.negotiation, pathParameters: {'id': '$matchId'});

  void openDeal(int id) =>
      pushNamed(Routes.deal, pathParameters: {'id': '$id'});

  void openDealPayment(int id) =>
      pushNamed(Routes.dealPayment, pathParameters: {'id': '$id'});

  /// Leave a finished payment for its request (J7D).
  ///
  /// A payment screen is usually pushed *from* the request, so "View request"
  /// pops back onto it; pushing another copy would leave the settled payment
  /// underneath, one Back away. Anywhere else — the payment was reached
  /// straight from request creation — the payment screen is replaced, so Back
  /// never returns to a payable form. The whole app is never reset to Home.
  void leavePaymentForRequest(int requestId) => _leavePaymentFor(
    Routes.requestDetail,
    '/requests/$requestId',
    {'id': '$requestId'},
  );

  /// Leave a finished payment for its delivery. See [leavePaymentForRequest].
  void leavePaymentForDeal(int dealId) =>
      _leavePaymentFor(Routes.deal, '/deals/$dealId', {'id': '$dealId'});

  /// Leave a finished handover for its delivery. See [leavePaymentForRequest].
  void leaveHandoverForDeal(int dealId) => leavePaymentForDeal(dealId);

  void _leavePaymentFor(
    String name,
    String location,
    Map<String, String> pathParameters,
  ) {
    final router = GoRouter.maybeOf(this);
    if (router == null) return;
    final matches = router.routerDelegate.currentConfiguration.matches;
    final below = matches.length >= 2 ? matches[matches.length - 2] : null;
    if (below?.matchedLocation == location && canPop()) {
      pop();
      return;
    }
    pushReplacementNamed(name, pathParameters: pathParameters);
  }

  void openRecipient(int dealId) =>
      pushNamed(Routes.dealRecipient, pathParameters: {'id': '$dealId'});

  /// A settled payment hands off to the recipient form in its place, so the
  /// form's save or Back lands on the delivery screen.
  void replaceWithRecipient(int dealId) => pushReplacementNamed(
    Routes.dealRecipient,
    pathParameters: {'id': '$dealId'},
  );

  void openPickup(int dealId) =>
      pushNamed(Routes.dealPickup, pathParameters: {'id': '$dealId'});

  void openDelivery(int dealId) =>
      pushNamed(Routes.dealDelivery, pathParameters: {'id': '$dealId'});

  void openCancel(int dealId) =>
      pushNamed(Routes.dealCancel, pathParameters: {'id': '$dealId'});

  /// A sender's answer to new times, or what they were told about them.
  void openScheduleChange(int dealId) =>
      pushNamed(Routes.dealScheduleChange, pathParameters: {'id': '$dealId'});

  void openChangeTimes(int journeyId) => pushNamed(
    Routes.journeyChangeTimes,
    pathParameters: {'id': '$journeyId'},
  );

  /// [score] is the star already tapped, when there is one.
  void openRate(int dealId, {int? score}) => pushNamed(
    Routes.dealRate,
    pathParameters: {'id': '$dealId'},
    queryParameters: {if (score != null) 'score': '$score'},
  );

  void openDisputeForm(int dealId) =>
      pushNamed(Routes.disputeOpen, pathParameters: {'id': '$dealId'});

  void openDispute(int disputeId) =>
      pushNamed(Routes.disputeDetail, pathParameters: {'id': '$disputeId'});

  void openChatThread(int matchId, {int? dealId}) => pushNamed(
    Routes.chatThread,
    pathParameters: {'matchId': '$matchId'},
    queryParameters: {if (dealId != null) 'dealId': '$dealId'},
  );

  void openSupport({int? dealId}) => pushNamed(
    Routes.supportChat,
    queryParameters: {if (dealId != null) 'dealId': '$dealId'},
  );

  Future<void> openKyc() => pushNamed(Routes.kyc);

  Future<void> openPayoutMethods({PayoutRail? focus}) => pushNamed(
    Routes.profilePayoutMethods,
    queryParameters: {if (focus != null) 'rail': focus.wire},
  );
  void openPayoutDetail(String reference) =>
      pushNamed(Routes.payoutDetail, pathParameters: {'reference': reference});

  /// Opens the country → place picker.
  ///
  /// [current] is what the caller already holds, if anything. Passing it is
  /// what makes "change the pickup city" resume from the right country with
  /// the current choice marked, instead of restarting from a blank screen.
  /// [airportsFor] names the city whose airports are listed before the
  /// traveller types, for an airport-only pick that follows a chosen city.
  Future<CanonicalPlace?> pickCanonicalPlace({
    String? title,
    bool airportOnly = false,
    CanonicalPlace? current,
    CanonicalPlace? airportsFor,
  }) => pushNamed<CanonicalPlace>(
    Routes.locationPicker,
    queryParameters: {'title': ?title, if (airportOnly) 'airportOnly': 'true'},
    extra: LocationPickerArgs(current: current, airportsFor: airportsFor),
  );
}

/// What the place picker was opened with. A class rather than the bare place,
/// because an airport pick also needs the city the airports are for.
class LocationPickerArgs {
  const LocationPickerArgs({this.current, this.airportsFor});

  final CanonicalPlace? current;
  final CanonicalPlace? airportsFor;
}

/// Shown when a deep link points somewhere that no longer exists.
class RouteNotFoundScreen extends StatelessWidget {
  const RouteNotFoundScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpace.xxl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.explore_off_rounded, size: 40),
            const SizedBox(height: AppSpace.lg),
            FilledButton(
              onPressed: () => context.goHome(),
              child: const Text('Wassla'),
            ),
          ],
        ),
      ),
    ),
  );
}
