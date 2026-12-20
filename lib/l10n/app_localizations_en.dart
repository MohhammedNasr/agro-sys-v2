// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get ctrRegisterLoading => 'Loading contracts';

  @override
  String get ctrRegisterLoadError => 'Unable to load contracts.';

  @override
  String get ctrAddContract => 'Add contract';

  @override
  String get ctrRegistered => 'Contract added.';

  @override
  String get ctrSearch => 'Search contracts';

  @override
  String get ctrSearchHint => 'Search by number, name or customer';

  @override
  String get ctrClearSearch => 'Clear search';

  @override
  String get ctrStatus => 'Status';

  @override
  String get ctrAllStatuses => 'All statuses';

  @override
  String get ctrEmpty => 'No contracts';

  @override
  String get ctrNoResults => 'No results';

  @override
  String get ctrNoResultsHelp => 'Try another search or status.';

  @override
  String get ctrRegister => 'Contracts';

  @override
  String get ctrReference => 'Contract number';

  @override
  String get ctrContract => 'Contract';

  @override
  String get ctrActive => 'Active';

  @override
  String get ctrClosed => 'Closed';

  @override
  String get ctrDraft => 'Draft';

  @override
  String get ctrClient => 'Customer';

  @override
  String get ctrStartDate => 'Start date';

  @override
  String get ctrFile => 'Contract file';

  @override
  String get ctrReload => 'Refresh contract';

  @override
  String get ctrUnavailable => 'This contract is unavailable.';

  @override
  String get ctrSaved => 'Contract saved.';

  @override
  String get ctrLoading => 'Loading contract';

  @override
  String get ctrRetryLoad => 'Retry';

  @override
  String get ctrEventAdded => 'Event added.';

  @override
  String get ctrGoalAdded => 'Goal added.';

  @override
  String get ctrEdit => 'Edit contract';

  @override
  String get ctrPendingValue => 'Not entered';

  @override
  String get ctrKind => 'Contract type';

  @override
  String get ctrInstallation => 'Installation';

  @override
  String get ctrUnspecified => 'Unspecified';

  @override
  String get ctrEndDate => 'End date';

  @override
  String get ctrScope => 'Scope';

  @override
  String get ctrGoals => 'Goals';

  @override
  String get ctrAddGoal => 'Add goal';

  @override
  String get ctrNoGoals => 'No goals';

  @override
  String get ctrHistory => 'History';

  @override
  String get ctrAddEvent => 'Add event';

  @override
  String get ctrNoEvents => 'No events';

  @override
  String get ctrSource => 'Source';

  @override
  String get ctrTitle => 'Title';

  @override
  String get ctrSave => 'Save';

  @override
  String get ctrSaveDraft => 'Save draft';

  @override
  String get ctrInvalidEndDate => 'End date must be on or after start date.';

  @override
  String get ctrAddHistory => 'Add history entry';

  @override
  String get ctrSaveEvent => 'Save event';

  @override
  String get ctrSaveGoal => 'Save goal';

  @override
  String get ctrEventDate => 'Event date';

  @override
  String get ctrDueDate => 'Due date';

  @override
  String get ctrSourceHint => 'Source or reference';

  @override
  String get ctrNotes => 'Notes';

  @override
  String get ctrWriteDenied =>
      'You do not have permission to edit this contract.';

  @override
  String get ctrCancel => 'Cancel';

  @override
  String get ctrSaving => 'Saving…';

  @override
  String get ctrSelectDate => 'Select date';

  @override
  String get ctrRequired => 'Required';

  @override
  String get ctrClearDate => 'Clear date';

  @override
  String get ctrName => 'Contract name';

  @override
  String get ctrMore => 'More';

  @override
  String get ctrData => 'Details';

  @override
  String get ctrLoadError => 'Unable to load the contract.';

  @override
  String get ctrWriteError => 'Unable to save your changes.';

  @override
  String get ctrRetry => 'Retry';

  @override
  String get ctrDuplicate => 'This contract number already exists.';

  @override
  String get ctrOpenExisting => 'Open existing contract';

  @override
  String get ctrReview => 'Review changes';

  @override
  String get ctrConflict =>
      'Someone else changed this record. Review the latest version.';

  @override
  String get ctrCurrentValue => 'Current value';

  @override
  String get ctrProposedValue => 'Your changes';

  @override
  String get ctrKeepChanges => 'Keep changes';

  @override
  String get ctrDiscard => 'Discard changes';

  @override
  String get ctrDiscardQuestion => 'Discard unsaved changes?';

  @override
  String get ctrContinueEditing => 'Continue editing';

  @override
  String get ctrAscending => 'Ascending';

  @override
  String get ctrDescending => 'Descending';

  @override
  String get ctrNext => 'Next';

  @override
  String get ctrPrevious => 'Previous';

  @override
  String get ctrInvalidFields => 'Check the highlighted fields.';

  @override
  String get ctrLatestUnavailable => 'Latest version unavailable.';

  @override
  String get ctrPage => 'Page';

  @override
  String ctrDue(String date) {
    return 'Due $date';
  }

  @override
  String ctrRecorded(String date, String time) {
    return 'Recorded on $date at $time';
  }

  @override
  String ctrCount(String count) {
    return '$count contracts';
  }

  @override
  String ctrPageCount(String page, String total) {
    return 'Page $page of $total';
  }

  @override
  String get ctrInvalidDate => 'Enter a valid date.';

  @override
  String get ctrSearchKeyboard => 'Search with the keyboard';

  @override
  String get appName => 'AgroNova';

  @override
  String get connectTitle => 'Connect to Supabase';

  @override
  String get connectInstructions =>
      'Configure the project URL and publishable key in the environment file and restart AgroNova.';

  @override
  String get workspaceUnavailable => 'Workspace unavailable';

  @override
  String get waitingForAccess => 'Waiting for access';

  @override
  String get waitingHelp =>
      'Ask your company administrator to activate your membership.';

  @override
  String get retry => 'Retry';

  @override
  String get signOut => 'Sign out';

  @override
  String get signinTitle => 'Sign in to AgroNova';

  @override
  String get workEmail => 'Work email';

  @override
  String get password => 'Password';

  @override
  String get showPassword => 'Show password';

  @override
  String get hidePassword => 'Hide password';

  @override
  String get invalidEmail => 'Enter a valid email address.';

  @override
  String get passwordRequired => 'Enter your password.';

  @override
  String get signinAction => 'Sign in';

  @override
  String get signingIn => 'Signing in…';

  @override
  String get badCredentials => 'Check your email and password.';

  @override
  String get emailUnconfirmed => 'Confirm your email before signing in.';

  @override
  String get authExpired => 'Session expired. Please sign in again.';

  @override
  String get rateLimit => 'Too many requests. Try again later.';

  @override
  String get forbidden => 'Access denied.';

  @override
  String get duplicate => 'This record already exists.';

  @override
  String get invalidValues => 'Check the entered values.';

  @override
  String get lastAdmin => 'Keep at least one active administrator.';

  @override
  String get conflict => 'The record changed. Refresh and review it.';

  @override
  String get networkFailure => 'Unable to connect. Please try again.';

  @override
  String get sessionRefreshFailed => 'Could not refresh your session.';

  @override
  String get loadingWorkspace => 'Loading workspace';

  @override
  String get closePopup => 'Close';

  @override
  String get orgRoleAdmin => 'Company administrator';

  @override
  String get orgRoleManager => 'Manager';

  @override
  String get orgRoleEmployee => 'Employee';

  @override
  String get orgRoleViewer => 'Viewer';

  @override
  String get orgRequired => 'Required';

  @override
  String get orgCompany => 'Company';

  @override
  String get orgCompanyCreated => 'Company created.';

  @override
  String get orgAddCompany => 'Add company';

  @override
  String get orgCompanySaved => 'Company saved.';

  @override
  String get orgEditCompany => 'Edit company';

  @override
  String get orgCompanyName => 'Company name';

  @override
  String get orgCompanyCode => 'Company code';

  @override
  String get orgYourRole => 'Your role';

  @override
  String get orgEmployees => 'Employees';

  @override
  String get orgMembership => 'My membership';

  @override
  String get orgAddEmployee => 'Add employee';

  @override
  String get orgSearchEmployees => 'Search employees';

  @override
  String get orgNoResults => 'No results';

  @override
  String get orgNoEmployees => 'No employees';

  @override
  String get orgMembershipUnavailable => 'Membership unavailable.';

  @override
  String get orgPermissions => 'Permissions';

  @override
  String get orgRole => 'Role';

  @override
  String get orgAccess => 'Access';

  @override
  String get orgActive => 'Active';

  @override
  String get orgInactive => 'Inactive';

  @override
  String get orgSave => 'Save';

  @override
  String get orgConfirmAccess => 'Confirm access change';

  @override
  String get orgCancel => 'Cancel';

  @override
  String get orgApply => 'Apply';

  @override
  String get orgRestoreAccess => 'Restore access';

  @override
  String get orgRemoveAccess => 'Remove access';

  @override
  String get orgEmployeeAdded => 'Employee added.';

  @override
  String get orgEmployeeSaved => 'Employee saved.';

  @override
  String get orgEditEmployee => 'Edit employee';

  @override
  String get orgFullName => 'Full name';

  @override
  String get orgWorkEmail => 'Work email';

  @override
  String get orgEmailHint => 'The employee signs in with this email.';

  @override
  String get orgEmailInvalid => 'Enter a valid email address.';

  @override
  String get orgCompanyAccess => 'Company access';

  @override
  String get orgRecordUnavailable =>
      'This employee record is no longer available.';

  @override
  String get orgReviewDraft => 'Review your entries before saving.';

  @override
  String get orgReview => 'Review changes';

  @override
  String get orgSaving => 'Saving…';

  @override
  String get orgUnassignedRole => 'Unassigned role';

  @override
  String get orgReadPermissions =>
      'View contract files and personal membership details.';

  @override
  String get orgAdminPermissions =>
      'Manage companies, employee access, the directory and installation contracts.';

  @override
  String get orgManagerPermissions =>
      'View the employee directory and manage installation contracts.';

  @override
  String orgEditEmployeeNamed(String name) {
    return 'Edit $name';
  }

  @override
  String orgRoleChange(String previous, String next) {
    return 'Role will change from $previous to $next.';
  }

  @override
  String get orgEmployeeName => 'Employee name';

  @override
  String get orgWorkspaceChanged =>
      'Company access changed. Reopen this form in the intended company.';

  @override
  String get orgClearSearch => 'Clear search';

  @override
  String get orgCurrentValues => 'Currently saved values';

  @override
  String get orgDiscardTitle => 'Discard unsaved changes?';

  @override
  String get orgContinueEditing => 'Keep editing';

  @override
  String get orgDiscard => 'Discard changes';

  @override
  String get orgRetry => 'Retry';

  @override
  String get scopePicker => 'Select contract';

  @override
  String get scopeCompany => 'Company workspace';

  @override
  String get scopeDetails => 'Contract details';

  @override
  String get scopeInstallation => 'Installation workflow';

  @override
  String get scopeUnavailable =>
      'Check the link or select a contract from the company workspace.';

  @override
  String get flowSite => 'Site and foundation';

  @override
  String get flowSiteNote =>
      'Identify the installation point, sector and contractor. Check the foundation and record any obstacles.';

  @override
  String get flowInstall => 'Preparation, installation and power';

  @override
  String get flowInstallNote =>
      'Record each stage separately. Equipment can await electrical connection after mechanical installation.';

  @override
  String get flowInspect => 'Inspections and tests';

  @override
  String get flowInspectNote =>
      'Track UG, Zimmatic and Future of Egypt inspections, wet and dry tests, supervisors and documents.';

  @override
  String get flowAccept => 'Final handover';

  @override
  String get flowAcceptNote =>
      'Verify the signed Future of Egypt handover and match the equipment number.';

  @override
  String get shSettings => 'Settings';

  @override
  String get shBackToSettings => 'Back to settings';

  @override
  String get shOverview => 'Overview';

  @override
  String get shCompany => 'Company';

  @override
  String get shContracts => 'Contracts';

  @override
  String get shEmployees => 'Employees';

  @override
  String get shMembership => 'My membership';

  @override
  String get shPermissions => 'Permissions';

  @override
  String get shMenu => 'Menu';

  @override
  String get shSwitchCompany => 'Switch company';

  @override
  String get shSignOut => 'Sign out';

  @override
  String get shRefresh => 'Refresh';

  @override
  String get shRetry => 'Retry';

  @override
  String get shRefreshError => 'Could not refresh the workspace.';

  @override
  String get shPeriodLabel => 'Period';

  @override
  String get shPeriodAll => 'All periods';

  @override
  String get shLastUpdatedLabel => 'Last updated';

  @override
  String shDateAndTime(String date, String time) {
    return '$date · $time';
  }

  @override
  String get shActiveContracts => 'Active contracts';

  @override
  String get shDraftContracts => 'Draft contracts';

  @override
  String get shOpenRegister => 'Open register';

  @override
  String get ctrStartDateFilter => 'Filter start date';

  @override
  String get ctrStartFrom => 'Starting from';

  @override
  String get ctrStartTo => 'Starting through';

  @override
  String get ctrApplyDateFilter => 'Apply dates';

  @override
  String get ctrClearDateFilter => 'Clear dates';

  @override
  String get ctrInvalidDateRange => 'End date must be on or after start date.';

  @override
  String ctrStartFromValue(String date) {
    return 'From $date';
  }

  @override
  String ctrStartToValue(String date) {
    return 'To $date';
  }

  @override
  String get ctrDueDateFilter => 'Filter due date';

  @override
  String get ctrEventDateFilter => 'Filter event date';

  @override
  String get ctrRangeFrom => 'From';

  @override
  String get ctrRangeTo => 'To';

  @override
  String get ctrSearchGoals => 'Search goals';

  @override
  String get ctrSearchHistory => 'Search history';

  @override
  String get ctrNoSectionResults => 'No matching entries';

  @override
  String get wsCompanySearch => 'Search companies';

  @override
  String get wsNoCompanies => 'No companies';

  @override
  String get wsPrevious => 'Previous';

  @override
  String get wsNext => 'Next';

  @override
  String get wsUpdated => 'Workspace refreshed.';

  @override
  String wsPage(String page, String pages) {
    return 'Page $page of $pages';
  }

  @override
  String get draftChecking => 'Checking for saved drafts…';

  @override
  String get draftLocallySaved => 'Draft saved on this device.';

  @override
  String get draftLocallyRestored => 'Draft restored from this device.';

  @override
  String get draftLocalUnavailable => 'Local draft storage unavailable.';

  @override
  String get draftLocalClearFailed => 'Could not clear the local draft.';

  @override
  String get draftCloseQuestion => 'Keep your unsaved changes?';

  @override
  String get draftKeepLocal => 'Save draft on device';

  @override
  String get orgSearchHint => 'Search by name or email';

  @override
  String get orgAllRoles => 'All roles';

  @override
  String get orgAllMemberships => 'All memberships';

  @override
  String get orgClearFilters => 'Clear filters';

  @override
  String get orgEmployeesLoading => 'Loading employees';

  @override
  String get orgEmployeesLoadError => 'Could not load employees.';

  @override
  String get orgCreatedFrom => 'Created from';

  @override
  String get orgCreatedTo => 'Created through';

  @override
  String orgDateFilterValue(String label, String date) {
    return '$label · $date';
  }

  @override
  String orgEmployeeCount(String count) {
    return '$count employees';
  }

  @override
  String get orgApplyFilter => 'Apply';

  @override
  String get orgKeepLocalDraft => 'Keep draft and close';

  @override
  String get orgLocalDraftRestored => 'Draft restored from this device.';

  @override
  String get orgLocalDraftSaved => 'Draft saved on this device.';

  @override
  String get orgLocalDraftUnavailable =>
      'Unable to save the draft on this device.';
}
