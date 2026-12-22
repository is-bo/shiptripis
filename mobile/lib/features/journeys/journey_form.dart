/// The step-by-step journey form, shared by the create and edit screens.
///
/// The owner's phone test said the one long page did not take him to what was
/// missing: a field left empty was refused somewhere he could not see, and
/// Next did not put him back at the top of the new question. So the form is
/// split into the four questions a traveller actually answers, plus two pages
/// for details most trips leave alone, and **leaving a step is what validates
/// it**: the first refused Next scrolls the first invalid
/// field into view, focuses it when it takes typing, and says what is wrong.
///
/// One implementation, on purpose. The edit screen keeps what only it has —
/// loading, the blocked state, the proof notice and the confirm-before-save —
/// and hands the rest of the screen to this widget, so two route forms cannot
/// drift apart.
///
/// The body is one non-lazy scroll view, so every field of the current step is
/// laid out and always has a context to scroll to. A step change the traveller
/// asked for (Next, Back, an indicator tap) opens at the top and drops the
/// keyboard; a refused Next never does, because that one scrolls to its error
/// instead.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_state.dart';
import '../../core/api/api_exception.dart';
import '../../data/repositories.dart' show parcelCategoriesProvider;
import '../../design/components/forms.dart';
import '../../design/components/navigation.dart';
import '../../design/components/primitives.dart';
import '../../design/components/status.dart';
import '../../design/layout/app_scaffold.dart';
import '../../design/tokens.dart';
import '../../domain/transport_rules.dart';
import '../../l10n/app_localizations.dart';
import 'journey_form_steps.dart';
import 'journey_route_draft.dart';
import 'journey_route_steps.dart';

/// One anchor per field that can carry an error, so a refused Next can scroll
/// to it, and one focus node per text field among them.
class JourneyAnchors {
  final _keys = <String, GlobalKey>{};
  final _focusNodes = <String, FocusNode>{};

  Key key(String name) => _keys.putIfAbsent(name, GlobalKey.new);

  FocusNode focusNode(String name) =>
      _focusNodes.putIfAbsent(name, FocusNode.new);

  BuildContext? contextOf(String name) => _keys[name]?.currentContext;

  FocusNode? focusOf(String name) => _focusNodes[name];

  void dispose() {
    for (final node in _focusNodes.values) {
      node.dispose();
    }
  }
}

/// The step that owns a server refusal, so a save says where the problem is
/// instead of leaving the traveller on the last question.
JourneyFormStep journeyFailureStep(String code) => switch (code) {
  'journey_routes_invalid' => JourneyFormStep.space,
  'refused_categories' || 'category_exceptions' => JourneyFormStep.kinds,
  'journey_stop_invalid' => JourneyFormStep.pickup,
  'journey_stops_invalid' => JourneyFormStep.route,
  'journey_legs_disconnected' => JourneyFormStep.route,
  'journey_endpoints_mismatch' => JourneyFormStep.route,
  'journey_leg_mode_unavailable' => JourneyFormStep.legs,
  'journey_leg_endpoints_invalid' => JourneyFormStep.legs,
  'journey_leg_time_order_invalid' => JourneyFormStep.legs,
  'journey_leg_time_invalid' => JourneyFormStep.legs,
  'journey_leg_arrival_required' => JourneyFormStep.legs,
  'journey_leg_not_found' => JourneyFormStep.legs,
  _ => JourneyFormStep.review,
};

class JourneyForm extends ConsumerStatefulWidget {
  const JourneyForm({
    required this.draft,
    required this.notes,
    required this.busy,
    required this.isEditing,
    required this.saveLabel,
    required this.onSave,
    this.validateFutureDepartures = false,
    this.now,
    this.header,
    this.fieldErrors = const FieldErrorMap.empty(),
    super.key,
  });

  final JourneyRouteDraft draft;
  final TextEditingController notes;

  /// True while a save is in flight; the footer cannot be pressed again.
  final bool busy;

  /// Editing a journey whose answers all exist: every step whose earlier
  /// steps are valid can be opened straight from the indicator.
  final bool isEditing;

  final String saveLabel;

  /// Performs the write. Returns the server's refusal, or null on success.
  final Future<ApiException?> Function() onSave;

  final bool validateFutureDepartures;

  /// The clock the future-departure rule reads, when a test fixes it.
  final DateTime Function()? now;

  /// Shown above the question on every step: the edit screen's proof notice.
  final Widget? header;

  /// Server field errors of the last refusal.
  final FieldErrorMap fieldErrors;

  @override
  ConsumerState<JourneyForm> createState() => _JourneyFormState();
}

class _JourneyFormState extends ConsumerState<JourneyForm> {
  JourneyFormStep _step = JourneyFormStep.route;

  /// Steps whose problems are visible. A step joins this set when the
  /// traveller tries to leave it or a server refusal lands on it, and never
  /// leaves, so walking back to a step still shows what is wrong with it.
  final _revealed = <JourneyFormStep>{};

  final _scroll = ScrollController();
  final _anchors = JourneyAnchors();

  /// True from the tap that saves until the screen reports back, so a second
  /// tap of the same button cannot start a second create.
  bool _submitting = false;

  /// True when the last save was refused somewhere other than the review, so
  /// the jump backwards explains itself.
  bool _bouncedBySubmit = false;

  static const _claimedFields = {
    'start_place_id',
    'destination_place_id',
    'legs',
    'stops',
    'excluded_routes',
    'refused_categories',
    'category_exceptions',
    'accepts_fragile',
    'max_parcel_size',
    'notes',
  };

  @override
  void initState() {
    super.initState();
    // Fires now with whatever is cached and again when the answer changes. The
    // draft only records the list; it never rewrites a leg because of it.
    ref.listenManual(
      seaCrossingsProvider,
      (_, next) => widget.draft.setSeaCrossings(next.value),
      fireImmediately: true,
    );
    // The active catalogue decides which saved refusals and child exceptions
    // still exist; a loading, failed or empty read never prunes them.
    ref.listenManual(parcelCategoriesProvider(null), (_, next) {
      final roots = next.value;
      if (roots == null || roots.isEmpty) return;
      widget.draft.syncActiveCategories(
        roots.map((root) => root.key),
        activeChildKeys: [
          for (final root in roots)
            for (final child in root.children) child.key,
        ],
      );
    }, fireImmediately: true);
  }

  @override
  void dispose() {
    _scroll.dispose();
    _anchors.dispose();
    super.dispose();
  }

  L get _l => L.of(context);

  // -------------------------------------------------------------------------
  // Navigation
  // -------------------------------------------------------------------------

  void _goToStep(int index) {
    if (index > _step.index) {
      // The indicator only offers what this rule allows; it lives here too,
      // because a forward jump is a validation decision, not a display one.
      for (var i = 0; i < index; i++) {
        if (!_stepIsValid(JourneyFormStep.counted[i])) return;
      }
    }
    _show(JourneyFormStep.counted[index]);
  }

  void _show(JourneyFormStep step) {
    setState(() {
      _step = step;
      _bouncedBySubmit = false;
    });
    _jumpToTop();
  }

  void _back() {
    if (widget.busy || _step == JourneyFormStep.route) return;
    _show(_step.parent ?? JourneyFormStep.counted[_step.index - 1]);
  }

  /// Puts a newly shown step at its top and lets go of the keyboard the old
  /// step was using. Only ever called after a step change the traveller asked
  /// for; a refused Next keeps the scroll where its error is.
  void _jumpToTop() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_scroll.hasClients) _scroll.jumpTo(0);
      FocusManager.instance.primaryFocus?.unfocus();
    });
  }

  void _next() {
    if (widget.busy || _submitting) return;
    final draft = widget.draft;
    if (_step == JourneyFormStep.route && !draft.hasBothEnds) {
      // The one thing missing is a city, so the button goes and asks for it.
      unawaited(
        pickJourneyEndpoint(context, draft, isOrigin: draft.stops.isEmpty),
      );
      return;
    }
    setState(() => _revealed.add(_step));
    if (!_stepIsValid(_step)) {
      _announceAndFocusFirstProblem();
      return;
    }
    if (_step.parent case final parent?) {
      _show(parent);
      return;
    }
    // The routes are settled once this step is left; a window on a stop no
    // enabled route touches has no card to remove it from.
    if (_step == JourneyFormStep.space) _clearRolelessStopWindows();
    if (_step != JourneyFormStep.review) {
      _show(JourneyFormStep.counted[_step.index + 1]);
      return;
    }
    // The last button re-checks every step, not just this one. Reaching the
    // review means earlier steps were valid on the way in; a draft that
    // changed under the form must land on the question that now blocks it,
    // not be posted for a server to refuse.
    _clearRolelessStopWindows();
    for (final step in JourneyFormStep.values) {
      if (_stepIsValid(step)) continue;
      setState(() {
        _revealed.add(step);
        _step = step;
      });
      _announceAndFocusFirstProblem();
      return;
    }
    _submitting = true;
    unawaited(_save());
  }

  Future<void> _save() async {
    try {
      final refusal = await widget.onSave();
      if (!mounted || refusal == null) return;
      final categoryRefused =
          refusal.fieldErrors.containsKey('refused_categories') ||
          refusal.fieldErrors.containsKey('category_exceptions') ||
          refusal.code.raw == 'refused_categories' ||
          refusal.code.raw == 'category_exceptions';
      if (categoryRefused) {
        // The cached catalogue may be stale; fetching it again prunes retired
        // keys and exposes a draft left with nothing accepted.
        ref.invalidate(parcelCategoriesProvider(null));
      }
      var owner = journeyFailureStep(refusal.code.raw);
      if (owner == JourneyFormStep.review && categoryRefused) {
        owner = JourneyFormStep.kinds;
      }
      setState(() {
        _revealed.add(owner);
        _bouncedBySubmit = owner != _step;
        _step = owner;
      });
      _announceAndFocusFirstProblem();
    } finally {
      _submitting = false;
    }
  }

  // -------------------------------------------------------------------------
  // Validation
  // -------------------------------------------------------------------------

  bool _stepIsValid(JourneyFormStep step) {
    if ((step == JourneyFormStep.space || step == JourneyFormStep.kinds) &&
        _noCategoryAccepted()) {
      return false;
    }
    return widget.draft.stepIsValid(
      step,
      routeCopyOf(context),
      now: widget.now?.call(),
      validateFutureDepartures: widget.validateFutureDepartures,
    );
  }

  /// True when the active catalogue is known and non-empty yet the draft
  /// accepts none of it — reachable after a catalogue refresh or an edit. A
  /// loading, failed or offline read leaves the question to the server.
  bool _noCategoryAccepted() {
    final roots = ref.read(parcelCategoriesProvider(null)).value;
    if (roots == null || roots.isEmpty) return false;
    return widget.draft.acceptedCount(roots) == 0;
  }

  /// The highest step whose earlier steps are all valid: the edit screen's
  /// forward taps. Creating sends null, so only earlier steps open.
  int? _maxTappableIndex() {
    var highest = 0;
    for (var i = 1; i < JourneyFormStep.counted.length; i++) {
      if (!_stepIsValid(JourneyFormStep.counted[i - 1])) break;
      highest = i;
    }
    return highest;
  }

  /// Drops the window of every stop no enabled route starts or ends at: the
  /// pickup step gives such a stop no card, so it could never be removed.
  void _clearRolelessStopWindows() {
    for (var i = 0; i < widget.draft.stops.length; i++) {
      final roles = journeyStopRoles(widget.draft, i);
      if (!roles.pickup && !roles.dropoff) widget.draft.clearStopWindow(i);
    }
  }

  /// What is wrong with [step], in the order it appears on screen.
  List<({String anchor, String message})> _problems(JourneyFormStep step) {
    final l = _l;
    final draft = widget.draft;
    final copy = routeCopyOf(context);
    final problems = <({String anchor, String message})>[];
    void add(String anchor, String? message) {
      if (message == null || problems.any((p) => p.anchor == anchor)) return;
      problems.add((anchor: anchor, message: message));
    }

    switch (step) {
      case JourneyFormStep.route:
        for (var i = 1; i < draft.stops.length; i++) {
          if (draft.issuesFor(i - 1, copy).stopsAreTheSamePlace) {
            add('stop-$i', l.routeStopSameAsPrevious);
          }
        }
      case JourneyFormStep.legs:
        for (var i = 0; i < draft.segments.length; i++) {
          final issues = draft.issuesFor(
            i,
            copy,
            now: widget.validateFutureDepartures || widget.now != null
                ? (widget.now?.call() ?? DateTime.now())
                : null,
            pastDepartureError: l.validationDateInPast,
          );
          if (issues.sea != null) {
            add('leg-$i-sea', seaRefusalCopy(l, issues.sea!));
          }
          if (issues.needsAirports) {
            if (journeyStopNeedsAirport(draft, i)) {
              add('stop-$i-airport', l.routeFlightAirportsRequired);
            }
            if (journeyStopNeedsAirport(draft, i + 1)) {
              add('stop-${i + 1}-airport', l.routeFlightAirportsRequired);
            }
          }
          if (issues.flightNumber != null) {
            add('leg-$i-flight', issues.flightNumber);
          }
          if (issues.depart != null) add('leg-$i-depart', issues.depart);
          if (issues.arrive != null) add('leg-$i-arrive', issues.arrive);
        }
      case JourneyFormStep.space:
        if (!draft.perLegCapacity) {
          final shared = draft.sharedCapacityIssues(copy);
          add('shared-capacity', shared.capacity);
          add('shared-parcels', shared.parcels);
        } else {
          for (var i = 0; i < draft.segments.length; i++) {
            final issues = draft.issuesFor(i, copy);
            add('leg-$i-capacity', issues.capacity);
            add('leg-$i-parcels', issues.parcels);
          }
        }
        if (_noCategoryAccepted()) add('carry', l.routeCarryLastOne);
      case JourneyFormStep.pickup:
        for (var i = 0; i < draft.stops.length; i++) {
          add('stop-$i-window', draft.stopIssuesFor(i, copy).window);
        }
      case JourneyFormStep.kinds:
        if (_noCategoryAccepted()) add('kinds', l.routeCarryLastOne);
      case JourneyFormStep.review:
        break;
    }
    return problems;
  }

  /// Says what is wrong, then puts the cursor on it.
  ///
  /// The announcement is the only feedback a screen-reader user gets from a
  /// button that declines to advance; the scroll is the only feedback a
  /// sighted user gets when the offending field is below the fold.
  void _announceAndFocusFirstProblem() {
    final l = _l;
    final problems = _problems(_step);
    if (problems.isEmpty) return;

    final view = View.maybeOf(context);
    if (view != null) {
      unawaited(
        SemanticsService.sendAnnouncement(
          view,
          problems.length == 1
              ? problems.first.message
              : l.formFixCountBeforeContinuing(problems.length),
          Directionality.of(context),
        ),
      );
    }

    // After the frame, because the error text this scrolls to has only just
    // been asked for and is not laid out yet.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final first = problems.first.anchor;
      final anchorContext = _anchors.contextOf(first);
      if (anchorContext != null) {
        unawaited(
          Scrollable.ensureVisible(
            anchorContext,
            duration: const Duration(milliseconds: 250),
            curve: Curves.easeOut,
            alignment: 0.15,
          ),
        );
      }
      _anchors.focusOf(first)?.requestFocus();
    });
  }

  String _footerProblemMessage() {
    final count = _problems(_step).length;
    return count <= 1
        ? _l.formFixBeforeContinuing
        : _l.formFixCountBeforeContinuing(count);
  }

  // -------------------------------------------------------------------------
  // Build
  // -------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final l = _l;
    // Recompute step validity when the catalogue arrives or refreshes.
    ref.watch(parcelCategoriesProvider(null));
    final unclaimed = widget.fieldErrors.unclaimed(_claimedFields);
    final counted = _step.parent == null;
    // Nothing chosen yet: leaving is an answer too.
    final canSkip =
        _step == JourneyFormStep.pickup && !_revealed.contains(_step);

    return PopScope(
      // Android back walks the form; only the first step leaves it.
      canPop: _step == JourneyFormStep.route,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: ListenableBuilder(
        listenable: widget.draft,
        builder: (context, _) => AppScaffold(
          topBar: AppTopBar(
            title: _question(l),
            subtitle: _step == JourneyFormStep.kinds ? l.routeCarryHelp : null,
            showBack: true,
            middle: counted
                ? Padding(
                    padding: const EdgeInsetsDirectional.only(end: AppSpace.md),
                    child: AppStepIndicator(
                      currentIndex: _step.index,
                      steps: [
                        for (final step in JourneyFormStep.counted)
                          _name(l, step),
                      ],
                      onStepTapped: _goToStep,
                      maxTappableIndex: widget.isEditing
                          ? _maxTappableIndex()
                          : null,
                    ),
                  )
                : null,
            actions: [
              if (canSkip && widget.draft.hasNoWindow)
                AppButton(
                  label: l.actionSkip,
                  variant: AppButtonVariant.tertiary,
                  expand: false,
                  onPressed: _back,
                ),
            ],
          ),
          // One scroll view that lays out every child, step or not. A lazy one
          // forgets the fields a step has scrolled past, and an error on one
          // of them then has nothing to scroll back to.
          body: SingleChildScrollView(
            controller: _scroll,
            padding: AppScrollPadding.pageWithFooter(context),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (widget.header != null) ...[
                  widget.header!,
                  const SizedBox(height: AppSpace.lg),
                ],
                if (unclaimed.isNotEmpty) ...[
                  InfoNotice(
                    message: unclaimed.join('\n'),
                    tone: StatusTone.bad,
                    icon: Icons.error_outline_rounded,
                  ),
                  const SizedBox(height: AppSpace.lg),
                ],
                // The explanation for a jump the traveller did not ask for.
                if (_bouncedBySubmit) ...[
                  InfoNotice(
                    message: l.formServerRefusedOnStep,
                    tone: StatusTone.bad,
                    icon: Icons.report_problem_outlined,
                  ),
                  const SizedBox(height: AppSpace.lg),
                ],
                _stepBody(l),
              ],
            ),
          ),
          footer: _footer(l),
        ),
      ),
    );
  }

  Widget _footer(L l) {
    final draft = widget.draft;
    final needsTicket =
        _step == JourneyFormStep.review &&
        !widget.isEditing &&
        draft.segments.any((leg) => leg.mode != LegMode.drive);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // The button stays enabled on purpose: pressing it is how the
        // traveller finds out what is missing, and it takes them there.
        if (_revealed.contains(_step) && !_stepIsValid(_step)) ...[
          InfoNotice(
            message: _footerProblemMessage(),
            tone: StatusTone.bad,
            icon: Icons.error_outline_rounded,
          ),
          const SizedBox(height: AppSpace.md),
        ],
        AppButton(
          label: switch (_step) {
            JourneyFormStep.route when draft.stops.isEmpty =>
              l.journeyChooseStart,
            JourneyFormStep.route when !draft.hasBothEnds => l.journeyChooseEnd,
            JourneyFormStep.review => widget.saveLabel,
            JourneyFormStep.kinds || JourneyFormStep.pickup => l.actionSave,
            _ => l.actionNext,
          },
          isLoading: widget.busy,
          onPressed: widget.busy ? null : _next,
        ),
        if (needsTicket) ...[
          const SizedBox(height: AppSpace.md),
          Text(
            l.journeyNextTicket,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: context.colors.textSecondary,
            ),
          ),
        ],
      ],
    );
  }

  /// The one question of the step, as the page's title.
  String _question(L l) => switch (_step) {
    JourneyFormStep.route => l.journeyRouteWhere,
    JourneyFormStep.legs =>
      widget.draft.segments.length == 1 &&
              widget.draft.segments.first.mode.isFlight
          ? l.journeyWhenFly
          : l.journeyWhenLeave,
    JourneyFormStep.space => l.journeyCapacityTitle,
    JourneyFormStep.review => l.journeyReviewTitle,
    JourneyFormStep.kinds => l.routeCarryTitle,
    JourneyFormStep.pickup => l.journeyMeetTitle,
  };

  Widget _stepBody(L l) {
    final draft = widget.draft;
    final enabled = !widget.busy;
    final showErrors = _revealed.contains(_step);
    switch (_step) {
      case JourneyFormStep.route:
        return JourneyRouteStep(
          draft: draft,
          enabled: enabled,
          showErrors: showErrors,
          anchors: _anchors,
        );
      case JourneyFormStep.legs:
        final crossings = ref.watch(seaCrossingsProvider);
        final failed = crossings.hasError && !crossings.hasValue;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (failed && _seaCouldMatter()) ...[
              InfoNotice(
                title: l.routeSeaLinesFailedTitle,
                message: l.routeSeaLinesFailedBody,
                tone: StatusTone.waiting,
                icon: Icons.directions_boat_outlined,
                actionLabel: l.actionRetry,
                onAction: crossings.isLoading
                    ? null
                    : () => ref.invalidate(seaCrossingsProvider),
              ),
              const SizedBox(height: AppSpace.lg),
            ],
            JourneyLegsStep(
              draft: draft,
              enabled: enabled,
              showErrors: showErrors,
              validateFutureDepartures: widget.validateFutureDepartures,
              now: widget.now,
              anchors: _anchors,
            ),
          ],
        );
      case JourneyFormStep.kinds:
        return JourneyKindsStep(
          key: _anchors.key('kinds'),
          draft: draft,
          enabled: enabled,
        );
      case JourneyFormStep.space:
        return JourneySpaceStep(
          draft: draft,
          enabled: enabled,
          showErrors: showErrors,
          anchors: _anchors,
          onOpenKinds: () => _show(JourneyFormStep.kinds),
        );
      case JourneyFormStep.pickup:
        return JourneyPickupStep(
          draft: draft,
          enabled: enabled,
          showErrors: showErrors,
          anchors: _anchors,
        );
      case JourneyFormStep.review:
        return JourneyReviewStep(
          draft: draft,
          notes: widget.notes,
          enabled: enabled,
          fieldErrors: widget.fieldErrors,
          onOpen: _show,
        );
    }
  }

  /// Sea matters only where a ferry could be chosen or already is, so the
  /// failure notice stays quiet for a route that is entirely European road.
  bool _seaCouldMatter() {
    final draft = widget.draft;
    final stops = draft.stops;
    for (var i = 0; i < draft.segments.length; i++) {
      if (draft.segments[i].mode.isSea) return true;
      if (flightIsRequired(
        stops[i].place.countryCode,
        stops[i + 1].place.countryCode,
      )) {
        return true;
      }
    }
    return false;
  }
}

/// What a screen reader calls a step of the bar.
String _name(L l, JourneyFormStep step) => switch (step) {
  JourneyFormStep.route => l.journeyStepRoute,
  JourneyFormStep.legs => l.journeyStepLegs,
  JourneyFormStep.space || JourneyFormStep.kinds => l.journeyStepCapacity,
  JourneyFormStep.review || JourneyFormStep.pickup => l.journeyStepReview,
};
