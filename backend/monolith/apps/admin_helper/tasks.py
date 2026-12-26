"""How an admin does each thing in the console (spec 20.5, plan L15).

The helper's ``tasks`` answer. One entry per thing an admin can do in the
console, keyed to the capability of the console page it starts on (any of
them opens it, exactly as on that page) and to that page's route. The steps
are written here, once, so an assistant never makes up a procedure.

Every console route is either covered by a task (`Task.covers`) or named in
`NO_TASK` with the reason, and a test holds both lists to the console's
routes, so the how-to cannot fall behind the console.

The helper changes that do the same thing as a task name it themselves
(`apps.admin_helper.actions.Action.task`), so the ``tasks`` answer lists them
without a second list here (L16).
"""

from __future__ import annotations

from dataclasses import dataclass


@dataclass(frozen=True, slots=True)
class Task:
    code: str
    title: str
    #: Example questions an admin asks for this task.
    asks: tuple[str, ...]
    #: Plain sentences, in order.
    steps: tuple[str, ...]
    #: The capabilities of the console page the task starts on: any opens it.
    permission: tuple[str, ...]
    #: The console page the task starts on (a route that takes no argument).
    route: str
    #: Every console route the task explains, ``route`` included.
    covers: tuple[str, ...]
    #: True when the work means looking at a document: the helper cannot
    #: decide it, only send the admin to it.
    needs_document: bool = False


TASKS: tuple[Task, ...] = (
    # --- the day's work -----------------------------------------------------------
    Task(
        code="see_my_work",
        title="See what needs you now",
        asks=("What should I do first?", "Is anything urgent?"),
        steps=(
            "Open Overview.",
            "Read the list under What needs attention from the top: the most urgent work is first.",
            "Open an item to go to its queue. A queue with nothing waiting says so at the end.",
        ),
        permission=("view_dashboard",),
        route="admin_console:overview",
        covers=("overview",),
    ),
    # --- people -------------------------------------------------------------------
    Task(
        code="find_person",
        title="Find a person and see their activity",
        asks=("Who is this sender?", "What has this traveler done on Wassla?"),
        steps=(
            "Open People.",
            "Search by name or email, or follow the person's name from any delivery, dispute or payment.",
            "Their page shows what needs attention first, then their requests, trips, deliveries and payments.",
        ),
        permission=("view_users",),
        route="admin_console:users",
        covers=("users", "user-detail"),
    ),
    Task(
        code="hide_public_profile",
        title="Hide or show a person's public profile",
        asks=("How do I hide someone's public profile?", "How do I show a hidden profile again?"),
        steps=(
            "Open the person's page from People.",
            "In the Discovery section, press Hide profile (or Show profile again on a hidden one).",
            "Write the reason, then confirm with the same button.",
        ),
        permission=("manage_users",),
        route="admin_console:users",
        covers=("user-profile-visibility",),
    ),
    Task(
        code="ban_account",
        title="Ban a member's account, or restore it",
        asks=("How do I ban this account?", "How do I let a banned member sign in again?"),
        steps=(
            "Open the person's page from People.",
            "Press Ban account at the top (Restore account on a banned one).",
            "Write the reason. It stays internal. Then press the same button.",
            "A ban signs the person out at once. Their deliveries, payments and payouts are not changed: "
            "handle those on their own pages.",
        ),
        permission=("manage_users",),
        route="admin_console:users",
        covers=("user-ban",),
    ),
    Task(
        code="delete_account",
        title="Delete the account of a member who asked by email",
        asks=("Someone emailed us to delete their account. What do I do?", "Why can't I delete this account yet?"),
        steps=(
            "Check that the email came from the address of the account. Sender addresses can be faked: "
            "write back to that address and wait for their answer.",
            "Open the person's page from People and press Delete account at the top.",
            "Enter the address the request came from and the reason, then press Delete account. It cannot be undone.",
            "If nothing is open, the account is erased at once. If something is still open, the account is limited at once "
            "(parcels without a traveler are cancelled and refunded, trips without a delivery cancelled), shows as Being deleted "
            "in People, Asked to leave, and deletes itself within an hour of the last open item finishing.",
            "Answer their email to tell them it is done or started; if anything was still open, they also get an email when "
            "deletion finishes. Staff and already-leaving accounts cannot be started here. A banned account may be deleted "
            "here; its email address stays blocked for 3 years.",
        ),
        permission=("manage_users",),
        route="admin_console:users",
        covers=("user-delete",),
    ),
    Task(
        code="preservation_orders",
        title="Place or lift a preservation order",
        asks=("How do I preserve case evidence?", "How do I lift a preservation order?"),
        steps=(
            "Open the member in People. If you are a party to the case, another Super Admin must act.",
            "To protect the account and its linked cases, select Place a preservation order and enter its reference.",
            "To end one order, verify the release and select Lift order beside the matching reference.",
            "Enter the reason and confirm in the console. Other active orders continue to protect the records.",
        ),
        permission=("manage_users",),
        route="admin_console:users",
        covers=("preservation-place", "preservation-lift"),
    ),
    Task(
        code="remove_profile_photo",
        title="Remove a member's profile photo",
        asks=("How do I remove an offensive profile photo?", "Can a member add a new photo after I removed one?"),
        steps=(
            "Open the person's page from People. Their photo is at the top, in place of their initials.",
            "Press Remove photo, look at the photo shown, and write the reason. The member sees this reason.",
            "Press Remove photo again. Nobody sees the photo any more and the stored image is deleted.",
            "If the member changed their photo while the page was open, nothing is removed: look at the new one.",
            "The member may add a different photo later. If they keep adding unsuitable ones, a Super Admin can ban the account.",
        ),
        permission=("moderate_profile_photos",),
        route="admin_console:users",
        covers=("user-photo-remove",),
    ),
    # --- verification -------------------------------------------------------------
    Task(
        code="review_id_check",
        title="Review an ID check",
        asks=("How do I approve a traveler's ID?", "What do I do with an ID check?"),
        steps=(
            "Open Trust & safety, then IDs and tickets, the ID checks tab. The oldest check is first.",
            "Open a check and look at the document and the selfie.",
            "Press Approve, Ask for a new upload (say what is wrong) or Reject.",
        ),
        permission=("view_kyc",),
        route="admin_console:kyc-queue",
        covers=("verification", "kyc-queue", "kyc-detail", "kyc-evidence"),
        needs_document=True,
    ),
    Task(
        code="review_ticket",
        title="Review a ticket",
        asks=("How do I approve a flight ticket?", "Why can't a traveler's flight be matched?"),
        steps=(
            "Open Trust & safety, then IDs and tickets, the Tickets tab. The oldest ticket is first.",
            "Open a ticket and compare it with the trip leg: date, route and the traveler's name.",
            "Press Approve, Ask for a new upload (say what is wrong) or Reject.",
        ),
        permission=("view_flight_proofs",),
        route="admin_console:proof-queue",
        covers=("proof-queue", "proof-detail", "proof-evidence"),
        needs_document=True,
    ),
    Task(
        code="confirm_payout_identity",
        title="Confirm a traveler's legal name for their payout method",
        asks=("What is a payout identity check?", "How do I confirm a legal name?"),
        steps=(
            "Open Trust & safety, then IDs and tickets, the Names for payouts tab. It opens on the checks asked of you.",
            "Open a check and compare the name on the payout method with the approved ID.",
            "Press Confirm the name. On a payout method's own page, Confirm identity and approve also approves the method.",
        ),
        permission=("attest_payout_identity",),
        route="admin_console:identity-checks",
        covers=("identity-checks", "identity-check-detail"),
        needs_document=True,
    ),
    Task(
        code="moderate_review",
        title="Decide a reported review",
        asks=("Someone reported a review. What do I do?", "How do I remove a rating?"),
        steps=(
            "Open Trust & safety, then Member reports, the Reviews tab. The oldest report is first.",
            "Open a review and read it as written and the reports about it.",
            "Choose Dismiss the reports, Hide the comment or Remove the rating, write the reason and confirm.",
            "A decision can be undone later with Lift the decision.",
        ),
        permission=("moderate_ratings",),
        route="admin_console:reviews",
        covers=("reviews", "review-detail"),
    ),
    Task(
        code="moderate_chat_message",
        title="Decide a reported chat message",
        asks=("Someone reported a chat message. What do I do?", "How do I remove an abusive message?"),
        steps=(
            "Open Trust & safety, then Member reports, the Messages tab. The oldest report is first; act within a day.",
            "Open a message and read it with the messages around it and the reports about it.",
            "Choose Dismiss the reports or Remove the message, write the reason and confirm. A removed message can be restored.",
            "If the sender keeps sending abuse, suspend them from their person page.",
        ),
        permission=("moderate_chat",),
        route="admin_console:chat-reports",
        covers=("chat-reports", "chat-report-detail"),
    ),
    Task(
        code="moderate_listing_report",
        title="Decide a reported public profile, trip or parcel request",
        asks=(
            "Someone reported a public listing. What do I do?",
            "How do I close reports about a trip?",
        ),
        steps=(
            "Open Trust & safety, then Member reports, the Listings tab. The targets with open reports are first; act within a day.",
            "Open a listing and read the reports about it. The person reported is never told who reported.",
            "Choose Dismiss the reports or Mark actioned, write the reason and confirm. Every open report of that listing closes together.",
            "If the listing itself must come down, hide the profile or the request, or pause the trip, on its own console page.",
        ),
        permission=("review_safety",),
        route="admin_console:listing-reports",
        covers=("listing-reports", "listing-report-detail"),
    ),
    # --- marketplace --------------------------------------------------------------
    Task(
        code="find_request",
        title="Find a delivery request",
        asks=("Where is parcel WSL-…?", "What did this sender ask to send?"),
        steps=(
            "Open Operations, then Parcels.",
            "Search by tracking number.",
            "The row shows its status, route and price; its delivery, once a traveler took it, is under Deliveries.",
        ),
        permission=("view_requests",),
        route="admin_console:requests",
        covers=("requests", "request-detail"),
    ),
    Task(
        code="hide_request",
        title="Hide or show a parcel request",
        asks=(
            "How do I take a request out of discovery?",
            "How do I show a hidden request again?",
        ),
        steps=(
            "Open the request from Operations, then Parcels.",
            "Press Hide this parcel (or Show it again on a parcel staff hid).",
            "Write the reason: the sender does not see it. The request's status and payments are not changed, and paid deliveries are not affected.",
        ),
        permission=("manage_requests",),
        route="admin_console:requests",
        covers=("request-visibility",),
    ),
    Task(
        code="decide_parcel_approval",
        title="Approve or reject a paid parcel awaiting approval",
        asks=(
            "How do I approve a paid parcel?",
            "What do I do with a paid request whose declared categories need approval?",
        ),
        steps=(
            "Open Trust & safety, then Parcel approvals. "
            "The Overview work list opens the same queue.",
            "Open the request and read its product declaration and deadline.",
            "Choose approve or reject, write the reason and confirm. The reason is kept internal: "
            "the sender only sees that the request was approved or rejected.",
            "Approving publishes the request to matching. Rejecting it starts a full refund of the "
            "posting payment to the original payment source.",
        ),
        permission=("manage_requests",),
        route="admin_console:requests",
        covers=("request-approval", "request-proof", "request-photo"),
    ),
    Task(
        code="look_at_journey",
        title="Look at a traveler's trip",
        asks=("What trip is this traveler on?", "Is this trip's ticket approved?"),
        steps=(
            "Open Operations, then Trips.",
            "Open the trip: Deliveries lists its deliveries, and Itinerary shows each segment's times, ticket state and Who is carrying.",
        ),
        permission=("view_journeys",),
        route="admin_console:journeys",
        covers=("journeys", "journey-detail"),
    ),
    Task(
        code="pause_journey",
        title="Pause or resume a traveler's trip",
        asks=("How do I stop a trip taking new offers?", "How do I resume a paused trip?"),
        steps=(
            "Open the trip from Operations, then Trips.",
            "Press Pause this trip (or Resume this trip on a trip staff paused).",
            "Write the reason: the traveler does not see it. Deliveries already paid are not affected.",
        ),
        permission=("manage_journeys",),
        route="admin_console:journeys",
        covers=("journey-pause",),
    ),
    Task(
        code="follow_delivery",
        title="Follow one delivery",
        asks=("Where is this delivery?", "Has the traveler picked it up?"),
        steps=(
            "Open Operations, then Deliveries, and search by tracking number.",
            "The deal page shows what each side owes, the handover and payout hold, its disputes and problems.",
            "What happened, in order, at the bottom is its full timeline.",
        ),
        permission=("view_deals",),
        route="admin_console:deals",
        covers=("deals", "deal-detail"),
    ),
    Task(
        code="add_note",
        title="Leave a staff note for other staff",
        asks=("How do I leave a note on this delivery?", "Where do staff write down what they found?"),
        steps=(
            "Open the deal, the dispute or the person's page.",
            "Under Staff notes, write what other staff should know and press Add note.",
            "Notes are for staff only and cannot be edited or deleted. Members never see them.",
        ),
        permission=("view_deals",),
        route="admin_console:deals",
        covers=("note-add",),
    ),
    Task(
        code="record_no_show",
        title="Record a no-show",
        asks=("The traveler did not come. What do I do?", "How do I record that the sender was not there?"),
        steps=(
            "Open Support, then Problems, and open the no-show report; or open the delivery and press Record a no-show.",
            "Talk to both people first.",
            "Choose who did not come, write a note and press Record the no-show. A traveler no-show refunds the sender in full.",
        ),
        permission=("record_no_show",),
        route="admin_console:problems",
        covers=("deal-no-show",),
    ),
    # --- disputes and problems ----------------------------------------------------
    Task(
        code="decide_dispute",
        title="Move a dispute along and decide it",
        asks=("How do I resolve a dispute?", "How do I ask for more evidence?"),
        steps=(
            "Open Support, then Disputes. Open the dispute.",
            "Read Money at stake, what each side says and the evidence.",
            "To ask for evidence or start the review, use Move the review along and press Update state.",
            "To decide, use Decide: choose the outcome, press See the result, read it, then press Confirm the decision.",
        ),
        permission=("view_disputes",),
        route="admin_console:disputes",
        covers=("disputes", "dispute-detail", "dispute-evidence", "dispute-proof", "deal-pickup-photo"),
    ),
    Task(
        code="handle_problem",
        title="Handle a reported problem",
        asks=("A sender reported a damaged parcel. What do I do?", "How do I close a problem report?"),
        steps=(
            "Open Support, then Problems. The reports waiting for staff are first.",
            "Open a report and read it in the reporter's words.",
            "Press I am looking into it with a short reason so the people know staff are on it.",
            "On a refusal at pickup, open the private photo and compare it with the posted one. If the parcel was different, press The parcel was different: the delivery ends and the traveler is compensated.",
            "When it is settled, press Close the report with a reason. Closing by itself never moves money.",
        ),
        permission=("view_disputes",),
        route="admin_console:problems",
        covers=("problems", "problem-detail"),
    ),
    # --- payments and refunds -----------------------------------------------------
    Task(
        code="check_payment",
        title="Check a payment",
        asks=("Did this sender pay?", "Why is this payment flagged?"),
        steps=(
            "Open Finance, then Payments, and search by tracking number or reference.",
            "Open the payment to see its order, its amount and what the provider recorded.",
        ),
        permission=("view_payment_attempts", "view_payment_orders"),
        route="admin_console:payments",
        covers=("payments", "payment-detail"),
    ),
    Task(
        code="reconcile_payment",
        title="Reconcile a flagged payment",
        asks=("Money arrived but no order took it. What do I do?", "How do I clear a payment alert?"),
        steps=(
            "Open the payment from Finance, then Payments.",
            "To ask the provider again, press Queue reconciliation.",
            "When the money is accounted for, press Archive attention item and write how it was resolved.",
        ),
        permission=("reconcile_finance",),
        route="admin_console:payments",
        covers=("payment-reconcile", "payment-resolve"),
    ),
    Task(
        code="request_refund",
        title="Request a refund",
        asks=("How do I refund a sender?",),
        steps=(
            "Open the payment from Finance, then Payments.",
            "Press Request refund, enter the amount and the reason, then press Request refund.",
            "The refund then appears under Finance, then Refunds.",
        ),
        permission=("issue_refunds",),
        route="admin_console:payments",
        covers=("refund-new",),
    ),
    Task(
        code="settle_refund",
        title="Settle a refund by hand",
        asks=("A refund is stuck. What do I do?",),
        steps=(
            "Open Finance, then Refunds, and open the refund to check its state.",
            "If it says still waiting for the card company or disputed at the bank, do not send money.",
            "If the card refund was refused, press I will send it by hand with a reason first to stop automatic retries.",
            "Only when the page offers Record external payment evidence, send the money outside Wassla and press Mark refund settled with its reference.",
        ),
        permission=("issue_refunds", "settle_manual_refunds"),
        route="admin_console:refunds",
        covers=("refunds", "refund-detail"),
    ),
    # --- payouts ------------------------------------------------------------------
    Task(
        code="follow_payout",
        title="Follow a traveler's payout",
        asks=("When will this traveler be paid?", "Why is this payout blocked?"),
        steps=(
            "Open Finance, then Payouts, the All tab, and open the payout.",
            "What is stopping this payout says what it waits for.",
            "A failed bank payout has Retry bank payout; Hold for Finance review stops it until a person releases the hold.",
        ),
        permission=("view_payouts",),
        route="admin_console:payouts",
        covers=("payouts", "payout-detail", "payout-evidence"),
    ),
    Task(
        code="finance_payouts",
        title="See every payout by stage",
        asks=("Which payouts are waiting?",),
        steps=(
            "Open Finance, then Payouts, the By Stripe tab.",
            "Each stage lists its payouts; open one to see what it waits for.",
        ),
        permission=("view_finance_summary",),
        route="admin_console:finance-payouts",
        covers=("finance-payouts",),
    ),
    Task(
        code="send_dzd_payout",
        title="Send a dinar payout by hand",
        asks=("How do I pay a traveler in dinars?",),
        steps=(
            "Open Finance, then Payouts, the By hand tab.",
            "Press Claim and prepare transfer on a payout, so nobody else sends it too.",
            "Follow the steps on the page: reveal the details, send the transfer from the bank, then record the transfer evidence.",
            "If you cannot finish, press Release the claim.",
        ),
        permission=("view_finance_summary",),
        route="admin_console:finance-dzd",
        covers=("finance-dzd",),
    ),
    Task(
        code="review_payout_method",
        title="Review a traveler's payout method",
        asks=("How do I approve a payout method?",),
        steps=(
            "Open Finance, then Payout methods, the Paid by hand tab.",
            "Open a method and check the details against the documents.",
            "Approve it, ask for a correction, or reject it. A name that needs confirming goes to a payout identity check first.",
        ),
        permission=("review_payout_profiles",),
        route="admin_console:payout-reviews",
        covers=("payout-reviews", "payout-review-detail", "payout-review-evidence"),
        needs_document=True,
    ),
    Task(
        code="check_payout_accounts",
        title="Check travelers' payout accounts",
        asks=("Can this traveler receive payouts?",),
        steps=(
            "Open Finance, then Payout methods, the Stripe accounts tab.",
            "Each traveler's row says whether their account can receive a payout and what is missing.",
        ),
        permission=("view_finance_summary",),
        route="admin_console:payout-accounts",
        covers=("payout-accounts",),
    ),
    Task(
        code="retire_payout_account",
        title="Retire a traveler's Stripe payout account",
        asks=("A traveler's Stripe account is for the wrong country. What do I do?",),
        steps=(
            "Open the person's page from People, and open the Payouts tab.",
            "Press Retire Stripe account and write the reason. A payout still in progress to the account blocks it.",
            "The traveler is offered payout setup again, and their next setup opens a new account for the country they declare.",
        ),
        permission=("retry_payouts",),
        route="admin_console:users",
        covers=("payout-account-retire",),
    ),
    Task(
        code="review_replacement_destination",
        title="Review a replacement Stripe payout account",
        asks=("What happens to a payout owed to a retired Stripe account?",),
        steps=(
            "Ask the traveler to confirm the new account on the affected payout.",
            "Open Finance, then Payouts, the All tab, and open that payout.",
            "Check the masked accounts and the traveler's confirmation. Only independent Finance staff can approve the change in the console with a reason.",
            "The original amount and release rules still apply.",
        ),
        permission=("view_payouts", "review_payout_profiles", "view_payout_sensitive"),
        route="admin_console:payouts",
        covers=("payout-approve-destination",),
    ),
    # --- finance overview ---------------------------------------------------------
    Task(
        code="finance_overview",
        title="See where the money is",
        asks=("How much money is held right now?",),
        steps=(
            "Open Finance, then Finance overview.",
            "It shows what needs Finance first, then the money held, owed and paid out.",
        ),
        permission=("view_finance_summary",),
        route="admin_console:finance-dashboard",
        covers=("finance-dashboard",),
    ),
    Task(
        code="finance_exceptions",
        title="See refunds and disputes that hold money",
        asks=("Which refunds and disputes hold money?",),
        steps=(
            "Open Finance, then Payouts, the Stopped tab.",
            "Open a payout to see why it is stopped. A refund line opens the refunds. Nothing on this page moves money.",
        ),
        permission=("view_finance_summary",),
        route="admin_console:finance-exceptions",
        covers=("finance-exceptions",),
    ),
    Task(
        code="reconcile_finance",
        title="Reconcile the books",
        asks=("Do the books balance?",),
        steps=(
            "Open Finance, then Accounting, the Summary tab.",
            "The first line says whether the books agree. Press The six checks, lower on the page, to see each one.",
        ),
        permission=("view_finance_summary",),
        route="admin_console:finance-reconciliation",
        covers=("finance-reconciliation", "finance-rows"),
    ),
    Task(
        code="export_finance",
        title="Download a finance export",
        asks=("How do I export the transactions?", "How do I get the commissions for a month?"),
        steps=(
            "Open Finance, then Accounting, the Exports tab.",
            "Choose the export and the dates, then press Download CSV.",
        ),
        permission=("export_finance",),
        route="admin_console:finance-exports",
        covers=("finance-exports",),
    ),
    Task(
        code="read_ledger",
        title="Read the ledger",
        asks=("Show me the ledger entries for this payment.",),
        steps=(
            "Open Finance, then Accounting, the Ledger tab.",
            "Filter by reference to see every entry one payment or payout made.",
        ),
        permission=("reconcile_finance",),
        route="admin_console:ledger",
        covers=("ledger",),
    ),
    # --- staff and settings -------------------------------------------------------
    Task(
        code="manage_staff",
        title="Invite staff and change their access",
        asks=("How do I invite a new admin?", "How do I remove someone's access?"),
        steps=(
            "Open Administration, then Staff and access.",
            "To invite someone, write their email and role under Invite someone and press Send the invitation.",
            "To change a role, open the person, choose the role and press Set the role.",
            "To block their sign-in, open the person and press Block sign-in.",
            "An invitation can be cancelled or sent again from the Invitations list.",
        ),
        permission=("manage_admins",),
        route="admin_console:staff",
        covers=("staff", "staff-role", "staff-access", "staff-invitation-action"),
    ),
    Task(
        code="reset_two_step",
        title="Reset a staff member's two-step sign-in",
        asks=("A colleague lost their phone. How do they sign in?",),
        steps=(
            "Open Administration, then Staff and access.",
            "Open the person, write the reason under Reset two-step sign-in and press Reset two-step.",
            "They set it up again at their next sign-in. Their AI helper keys stop too.",
        ),
        permission=("manage_admins",),
        route="admin_console:staff",
        covers=("staff-two-step-reset",),
    ),
    Task(
        code="change_settings",
        title="Change the business settings",
        asks=("How do I change the commission?", "How do I switch the AI helper off?"),
        steps=(
            "Open Administration, then Business settings.",
            "Open the subject in the list at the left, change it, give the reason, tick the box and press "
            "Save as version. Each save makes a new settings version.",
        ),
        permission=("view_settings",),
        route="admin_console:settings",
        covers=("settings",),
    ),
    Task(
        code="manage_catalogue",
        title="Look at the parcel catalogue, or learn how to edit it",
        asks=("Which parcel categories can senders pick?", "How do I change a parcel category?"),
        steps=(
            "Open Administration, then Parcel catalogue.",
            "Reading the catalogue needs view_settings. Adding or editing a category stays in the console: "
            "it needs both view_settings and manage_settings, a recent two-step code and a written reason.",
            "The helper only explains the catalogue and never offers to add or edit a category.",
        ),
        permission=("view_settings",),
        route="admin_console:catalogue",
        covers=("catalogue", "catalogue-new", "catalogue-edit"),
    ),
    # --- system -------------------------------------------------------------------
    Task(
        code="check_health",
        title="Check that the system is healthy",
        asks=("Is anything broken?", "Are payments and email working?"),
        steps=(
            "Open Administration, then System.",
            "A provider marked in red is enabled without what it needs to work; fix its configuration.",
        ),
        permission=("view_provider_health", "view_operational_incidents", "view_scheduled_jobs"),
        route="admin_console:system",
        covers=("system",),
    ),
    Task(
        code="check_jobs",
        title="See background jobs",
        asks=("Did any background job fail?",),
        steps=(
            "Open Administration, then Background jobs.",
            "It opens on Need a decision; the other tabs show the rest.",
            "Open a job to see what it is about, when it was tried and what went wrong.",
        ),
        permission=("view_scheduled_jobs", "view_operational_incidents"),
        route="admin_console:jobs",
        covers=("jobs", "job-detail"),
    ),
    Task(
        code="fix_job",
        title="Retry or resolve a failed background job",
        asks=("How do I retry a failed job?",),
        steps=(
            "Open the job from Administration, then Background jobs.",
            "Press Try again with a reason to run it again, or choose how it ends and press Close without trying again when it must not run.",
            "Several jobs can be handled at once: tick them on the list and press Apply to the selected jobs.",
        ),
        permission=("reconcile_finance", "manage_lifecycle"),
        route="admin_console:jobs",
        covers=("job-retry", "job-resolve", "job-bulk"),
    ),
    Task(
        code="check_email",
        title="Check failed email",
        asks=("Why did a person not get our email?",),
        steps=(
            "Open Administration, then Email queue, and open the Failed tab.",
            "Each row shows whom the email is for, why it failed and the tries made. Open it to see the refund, payment, parcel or delivery it is about.",
        ),
        permission=("view_provider_health",),
        route="admin_console:email",
        covers=("email", "email-detail"),
    ),
    Task(
        code="decide_email",
        title="Send a failed email again, or close it",
        asks=("How do I clear the failed emails?", "How do I send an email again?"),
        steps=(
            "Open Administration, then Email queue, and open the Failed tab.",
            "Open one email, or tick several, or choose all the emails on the page in the form under the list.",
            "Choose Try again or Close without sending, give a reason, tick the box and press Apply.",
            "An email older than two days cannot be sent again: close it. Closed emails stay under Cancelled.",
        ),
        permission=("reconcile_finance", "manage_lifecycle"),
        route="admin_console:email",
        covers=("email-decide",),
    ),
    # --- reference ----------------------------------------------------------------
    Task(
        code="browse_geography",
        title="Look up a city, airport or sea crossing",
        asks=("Which airports does Wassla know in Spain?",),
        steps=(
            "Open Administration, then Places and routes.",
            "Places are counted by country; ferry crossings are listed in their own section.",
        ),
        permission=("view_operational_incidents", "view_journeys"),
        route="admin_console:geography",
        covers=("geography",),
    ),
    Task(
        code="manage_sea_crossings",
        title="Add, turn on or turn off a sea crossing",
        asks=("How do I add a ferry crossing?",),
        steps=(
            "Open Administration, then Places and routes.",
            "To add one, use Add a crossing and press Add the crossing.",
            "To change one, press Turn on or Turn off beside it, write the reason and confirm with the same button.",
        ),
        permission=("manage_settings",),
        route="admin_console:geography",
        covers=("sea-crossing-new", "sea-crossing-toggle"),
    ),
    Task(
        code="read_audit_log",
        title="See who did what",
        asks=("Who changed this setting?", "What did this admin do today?"),
        steps=(
            "Open Administration, then Audit log.",
            "Search by staff email, record number or reason. Every staff action is there, with its reason.",
        ),
        permission=("view_audit_log",),
        route="admin_console:audit",
        covers=("audit",),
    ),
)

#: Console routes with no how-to, each with the reason.
NO_TASK: dict[str, str] = {
    "search": "Read-only console navigation.",
    "two-step": "Signing in; the admin is already signed in to use the helper.",
    "two-step-enrol": "Signing in; the admin is already signed in to use the helper.",
    "two-step-recovery-codes": "Signing in; recovery codes are never discussed with the helper.",
    "two-step-verify": "Signing in; the admin is already signed in to use the helper.",
    "two-step-recovery": "Signing in; recovery codes are never discussed with the helper.",
    "finance-control-plane": "A data feed of the Finance pages, not a page an admin works on.",
    "technical": "The owner's escape hatch into raw records, outside the guided console.",
    "ai-helper": "The helper's own keys are handled by the admin on the console, never through it.",
    "ai-helper-create": "The helper's own keys are handled by the admin on the console, never through it.",
    "ai-helper-stop": "The helper's own keys are handled by the admin on the console, never through it.",
    "ai-helper-skill": "The skill's own download, on the AI helper page.",
    "ai-helper-instructions": "The skill's own pasted text, on the AI helper page.",
    "ai-helper-change": "Confirming what the helper prepared is the admin's own click on the console.",
    "staff-alerts": "The admin's own work-email choice, under Administration.",
    "chat-report-photo": "Reported chat messages: chat contents never reach an assistant.",
    "support": "Wassla Support messages: chat contents never reach an assistant.",
    "support-chat": "Wassla Support messages: chat contents never reach an assistant.",
    "support-messages": "Wassla Support messages: chat contents never reach an assistant.",
    "support-photo": "Wassla Support photos: chat contents and photos never reach an assistant.",
    "dispute-chat": "Dispute chat: chat contents never reach an assistant.",
    "dispute-chat-photo": "Dispute chat photos: chat contents and photos never reach an assistant.",
    "user-retained-name": "Audited Finance reveal of a deleted account's accounting name, never through the helper.",
}

BY_CODE = {task.code: task for task in TASKS}
