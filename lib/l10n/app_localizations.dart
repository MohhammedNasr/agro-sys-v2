import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_ar.dart';
import 'app_localizations_en.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'l10n/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations)!;
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('ar'),
    Locale('en'),
  ];

  /// No description provided for @ctrRegisterLoading.
  ///
  /// In ar, this message translates to:
  /// **'جارٍ تحميل العقود'**
  String get ctrRegisterLoading;

  /// No description provided for @ctrRegisterLoadError.
  ///
  /// In ar, this message translates to:
  /// **'تعذّر تحميل العقود.'**
  String get ctrRegisterLoadError;

  /// No description provided for @ctrAddContract.
  ///
  /// In ar, this message translates to:
  /// **'إضافة عقد'**
  String get ctrAddContract;

  /// No description provided for @ctrRegistered.
  ///
  /// In ar, this message translates to:
  /// **'تمت إضافة العقد.'**
  String get ctrRegistered;

  /// No description provided for @ctrSearch.
  ///
  /// In ar, this message translates to:
  /// **'بحث في العقود'**
  String get ctrSearch;

  /// No description provided for @ctrSearchHint.
  ///
  /// In ar, this message translates to:
  /// **'بحث برقم العقد أو اسمه أو العميل'**
  String get ctrSearchHint;

  /// No description provided for @ctrClearSearch.
  ///
  /// In ar, this message translates to:
  /// **'مسح البحث'**
  String get ctrClearSearch;

  /// No description provided for @ctrStatus.
  ///
  /// In ar, this message translates to:
  /// **'الحالة'**
  String get ctrStatus;

  /// No description provided for @ctrAllStatuses.
  ///
  /// In ar, this message translates to:
  /// **'كل الحالات'**
  String get ctrAllStatuses;

  /// No description provided for @ctrEmpty.
  ///
  /// In ar, this message translates to:
  /// **'لا توجد عقود'**
  String get ctrEmpty;

  /// No description provided for @ctrNoResults.
  ///
  /// In ar, this message translates to:
  /// **'لا توجد نتائج'**
  String get ctrNoResults;

  /// No description provided for @ctrNoResultsHelp.
  ///
  /// In ar, this message translates to:
  /// **'جرّب تغيير البحث أو الحالة.'**
  String get ctrNoResultsHelp;

  /// No description provided for @ctrRegister.
  ///
  /// In ar, this message translates to:
  /// **'العقود'**
  String get ctrRegister;

  /// No description provided for @ctrReference.
  ///
  /// In ar, this message translates to:
  /// **'رقم العقد'**
  String get ctrReference;

  /// No description provided for @ctrContract.
  ///
  /// In ar, this message translates to:
  /// **'العقد'**
  String get ctrContract;

  /// No description provided for @ctrActive.
  ///
  /// In ar, this message translates to:
  /// **'نشط'**
  String get ctrActive;

  /// No description provided for @ctrClosed.
  ///
  /// In ar, this message translates to:
  /// **'مغلق'**
  String get ctrClosed;

  /// No description provided for @ctrDraft.
  ///
  /// In ar, this message translates to:
  /// **'مسودة'**
  String get ctrDraft;

  /// No description provided for @ctrClient.
  ///
  /// In ar, this message translates to:
  /// **'العميل'**
  String get ctrClient;

  /// No description provided for @ctrStartDate.
  ///
  /// In ar, this message translates to:
  /// **'تاريخ البدء'**
  String get ctrStartDate;

  /// No description provided for @ctrFile.
  ///
  /// In ar, this message translates to:
  /// **'ملف العقد'**
  String get ctrFile;

  /// No description provided for @ctrReload.
  ///
  /// In ar, this message translates to:
  /// **'تحديث ملف العقد'**
  String get ctrReload;

  /// No description provided for @ctrUnavailable.
  ///
  /// In ar, this message translates to:
  /// **'هذا العقد غير متاح.'**
  String get ctrUnavailable;

  /// No description provided for @ctrSaved.
  ///
  /// In ar, this message translates to:
  /// **'تم حفظ العقد.'**
  String get ctrSaved;

  /// No description provided for @ctrLoading.
  ///
  /// In ar, this message translates to:
  /// **'جارٍ تحميل ملف العقد'**
  String get ctrLoading;

  /// No description provided for @ctrRetryLoad.
  ///
  /// In ar, this message translates to:
  /// **'إعادة المحاولة'**
  String get ctrRetryLoad;

  /// No description provided for @ctrEventAdded.
  ///
  /// In ar, this message translates to:
  /// **'تمت إضافة الحدث.'**
  String get ctrEventAdded;

  /// No description provided for @ctrGoalAdded.
  ///
  /// In ar, this message translates to:
  /// **'تمت إضافة الهدف.'**
  String get ctrGoalAdded;

  /// No description provided for @ctrEdit.
  ///
  /// In ar, this message translates to:
  /// **'تعديل العقد'**
  String get ctrEdit;

  /// No description provided for @ctrPendingValue.
  ///
  /// In ar, this message translates to:
  /// **'غير مدخل'**
  String get ctrPendingValue;

  /// No description provided for @ctrKind.
  ///
  /// In ar, this message translates to:
  /// **'نوع العقد'**
  String get ctrKind;

  /// No description provided for @ctrInstallation.
  ///
  /// In ar, this message translates to:
  /// **'تركيبات'**
  String get ctrInstallation;

  /// No description provided for @ctrUnspecified.
  ///
  /// In ar, this message translates to:
  /// **'غير محدد'**
  String get ctrUnspecified;

  /// No description provided for @ctrEndDate.
  ///
  /// In ar, this message translates to:
  /// **'تاريخ الانتهاء'**
  String get ctrEndDate;

  /// No description provided for @ctrScope.
  ///
  /// In ar, this message translates to:
  /// **'نطاق العمل'**
  String get ctrScope;

  /// No description provided for @ctrGoals.
  ///
  /// In ar, this message translates to:
  /// **'أهداف العقد'**
  String get ctrGoals;

  /// No description provided for @ctrAddGoal.
  ///
  /// In ar, this message translates to:
  /// **'إضافة هدف'**
  String get ctrAddGoal;

  /// No description provided for @ctrNoGoals.
  ///
  /// In ar, this message translates to:
  /// **'لا توجد أهداف.'**
  String get ctrNoGoals;

  /// No description provided for @ctrHistory.
  ///
  /// In ar, this message translates to:
  /// **'سجل العقد'**
  String get ctrHistory;

  /// No description provided for @ctrAddEvent.
  ///
  /// In ar, this message translates to:
  /// **'إضافة حدث'**
  String get ctrAddEvent;

  /// No description provided for @ctrNoEvents.
  ///
  /// In ar, this message translates to:
  /// **'لا توجد أحداث مسجلة.'**
  String get ctrNoEvents;

  /// No description provided for @ctrSource.
  ///
  /// In ar, this message translates to:
  /// **'المصدر'**
  String get ctrSource;

  /// No description provided for @ctrTitle.
  ///
  /// In ar, this message translates to:
  /// **'العنوان'**
  String get ctrTitle;

  /// No description provided for @ctrSave.
  ///
  /// In ar, this message translates to:
  /// **'حفظ العقد'**
  String get ctrSave;

  /// No description provided for @ctrSaveDraft.
  ///
  /// In ar, this message translates to:
  /// **'حفظ المسودة'**
  String get ctrSaveDraft;

  /// No description provided for @ctrInvalidEndDate.
  ///
  /// In ar, this message translates to:
  /// **'تاريخ الانتهاء يسبق تاريخ البدء.'**
  String get ctrInvalidEndDate;

  /// No description provided for @ctrAddHistory.
  ///
  /// In ar, this message translates to:
  /// **'إضافة حدث'**
  String get ctrAddHistory;

  /// No description provided for @ctrSaveEvent.
  ///
  /// In ar, this message translates to:
  /// **'حفظ الحدث'**
  String get ctrSaveEvent;

  /// No description provided for @ctrSaveGoal.
  ///
  /// In ar, this message translates to:
  /// **'حفظ الهدف'**
  String get ctrSaveGoal;

  /// No description provided for @ctrEventDate.
  ///
  /// In ar, this message translates to:
  /// **'تاريخ الحدث'**
  String get ctrEventDate;

  /// No description provided for @ctrDueDate.
  ///
  /// In ar, this message translates to:
  /// **'تاريخ الاستحقاق'**
  String get ctrDueDate;

  /// No description provided for @ctrSourceHint.
  ///
  /// In ar, this message translates to:
  /// **'رقم الشهادة أو مرجع السجل'**
  String get ctrSourceHint;

  /// No description provided for @ctrNotes.
  ///
  /// In ar, this message translates to:
  /// **'ملاحظات'**
  String get ctrNotes;

  /// No description provided for @ctrWriteDenied.
  ///
  /// In ar, this message translates to:
  /// **'تغيّرت صلاحياتك في هذه الشركة.'**
  String get ctrWriteDenied;

  /// No description provided for @ctrCancel.
  ///
  /// In ar, this message translates to:
  /// **'إلغاء'**
  String get ctrCancel;

  /// No description provided for @ctrSaving.
  ///
  /// In ar, this message translates to:
  /// **'جارٍ الحفظ…'**
  String get ctrSaving;

  /// No description provided for @ctrSelectDate.
  ///
  /// In ar, this message translates to:
  /// **'اختيار تاريخ'**
  String get ctrSelectDate;

  /// No description provided for @ctrRequired.
  ///
  /// In ar, this message translates to:
  /// **'هذا الحقل مطلوب.'**
  String get ctrRequired;

  /// No description provided for @ctrClearDate.
  ///
  /// In ar, this message translates to:
  /// **'مسح التاريخ'**
  String get ctrClearDate;

  /// No description provided for @ctrName.
  ///
  /// In ar, this message translates to:
  /// **'اسم العقد'**
  String get ctrName;

  /// No description provided for @ctrMore.
  ///
  /// In ar, this message translates to:
  /// **'تفاصيل إضافية'**
  String get ctrMore;

  /// No description provided for @ctrData.
  ///
  /// In ar, this message translates to:
  /// **'البيانات'**
  String get ctrData;

  /// No description provided for @ctrLoadError.
  ///
  /// In ar, this message translates to:
  /// **'تعذّر تحميل ملف العقد.'**
  String get ctrLoadError;

  /// No description provided for @ctrWriteError.
  ///
  /// In ar, this message translates to:
  /// **'تعذّر الحفظ. تحقّق من الاتصال ثم أعد المحاولة.'**
  String get ctrWriteError;

  /// No description provided for @ctrRetry.
  ///
  /// In ar, this message translates to:
  /// **'إعادة المحاولة'**
  String get ctrRetry;

  /// No description provided for @ctrDuplicate.
  ///
  /// In ar, this message translates to:
  /// **'رقم العقد مستخدم بالفعل.'**
  String get ctrDuplicate;

  /// No description provided for @ctrOpenExisting.
  ///
  /// In ar, this message translates to:
  /// **'فتح العقد الموجود'**
  String get ctrOpenExisting;

  /// No description provided for @ctrReview.
  ///
  /// In ar, this message translates to:
  /// **'مراجعة التغييرات'**
  String get ctrReview;

  /// No description provided for @ctrConflict.
  ///
  /// In ar, this message translates to:
  /// **'عُدّل العقد أثناء عملك عليه.'**
  String get ctrConflict;

  /// No description provided for @ctrCurrentValue.
  ///
  /// In ar, this message translates to:
  /// **'القيمة الحالية'**
  String get ctrCurrentValue;

  /// No description provided for @ctrProposedValue.
  ///
  /// In ar, this message translates to:
  /// **'تعديلك المقترح'**
  String get ctrProposedValue;

  /// No description provided for @ctrKeepChanges.
  ///
  /// In ar, this message translates to:
  /// **'متابعة بتعديلاتي'**
  String get ctrKeepChanges;

  /// No description provided for @ctrDiscard.
  ///
  /// In ar, this message translates to:
  /// **'تجاهل التغييرات'**
  String get ctrDiscard;

  /// No description provided for @ctrDiscardQuestion.
  ///
  /// In ar, this message translates to:
  /// **'تجاهل التغييرات غير المحفوظة؟'**
  String get ctrDiscardQuestion;

  /// No description provided for @ctrContinueEditing.
  ///
  /// In ar, this message translates to:
  /// **'متابعة التعديل'**
  String get ctrContinueEditing;

  /// No description provided for @ctrAscending.
  ///
  /// In ar, this message translates to:
  /// **'ترتيب تصاعدي'**
  String get ctrAscending;

  /// No description provided for @ctrDescending.
  ///
  /// In ar, this message translates to:
  /// **'ترتيب تنازلي'**
  String get ctrDescending;

  /// No description provided for @ctrNext.
  ///
  /// In ar, this message translates to:
  /// **'الصفحة التالية'**
  String get ctrNext;

  /// No description provided for @ctrPrevious.
  ///
  /// In ar, this message translates to:
  /// **'الصفحة السابقة'**
  String get ctrPrevious;

  /// No description provided for @ctrInvalidFields.
  ///
  /// In ar, this message translates to:
  /// **'تحقّق من التواريخ والحقول المطلوبة.'**
  String get ctrInvalidFields;

  /// No description provided for @ctrLatestUnavailable.
  ///
  /// In ar, this message translates to:
  /// **'تعذّر جلب أحدث نسخة من العقد.'**
  String get ctrLatestUnavailable;

  /// No description provided for @ctrPage.
  ///
  /// In ar, this message translates to:
  /// **'صفحة سجل العقود'**
  String get ctrPage;

  /// No description provided for @ctrDue.
  ///
  /// In ar, this message translates to:
  /// **'الاستحقاق {date}'**
  String ctrDue(String date);

  /// No description provided for @ctrRecorded.
  ///
  /// In ar, this message translates to:
  /// **'سُجّل في {date}، {time}'**
  String ctrRecorded(String date, String time);

  /// No description provided for @ctrCount.
  ///
  /// In ar, this message translates to:
  /// **'عدد العقود: {count}'**
  String ctrCount(String count);

  /// No description provided for @ctrPageCount.
  ///
  /// In ar, this message translates to:
  /// **'الصفحة {page} من {total}'**
  String ctrPageCount(String page, String total);

  /// No description provided for @ctrInvalidDate.
  ///
  /// In ar, this message translates to:
  /// **'أدخل تاريخًا صحيحًا بصيغة سنة/شهر/يوم.'**
  String get ctrInvalidDate;

  /// No description provided for @ctrSearchKeyboard.
  ///
  /// In ar, this message translates to:
  /// **'اضغط Enter للانتقال إلى نتائج البحث.'**
  String get ctrSearchKeyboard;

  /// No description provided for @appName.
  ///
  /// In ar, this message translates to:
  /// **'AgroNova'**
  String get appName;

  /// No description provided for @connectTitle.
  ///
  /// In ar, this message translates to:
  /// **'إعداد الاتصال'**
  String get connectTitle;

  /// No description provided for @connectInstructions.
  ///
  /// In ar, this message translates to:
  /// **'شغّل Start Agronova.command على هذا الجهاز أو أدخل إعدادات اتصال Supabase الموضحة في دليل المشروع.'**
  String get connectInstructions;

  /// No description provided for @workspaceUnavailable.
  ///
  /// In ar, this message translates to:
  /// **'تعذّر فتح مساحة العمل'**
  String get workspaceUnavailable;

  /// No description provided for @waitingForAccess.
  ///
  /// In ar, this message translates to:
  /// **'بانتظار صلاحية الدخول'**
  String get waitingForAccess;

  /// No description provided for @waitingHelp.
  ///
  /// In ar, this message translates to:
  /// **'اطلب من مسؤول الشركة إضافة بريدك المؤكد إلى سجل الموظفين.'**
  String get waitingHelp;

  /// No description provided for @retry.
  ///
  /// In ar, this message translates to:
  /// **'إعادة المحاولة'**
  String get retry;

  /// No description provided for @signOut.
  ///
  /// In ar, this message translates to:
  /// **'تسجيل الخروج'**
  String get signOut;

  /// No description provided for @signinTitle.
  ///
  /// In ar, this message translates to:
  /// **'دخول الموظفين'**
  String get signinTitle;

  /// No description provided for @workEmail.
  ///
  /// In ar, this message translates to:
  /// **'بريد العمل'**
  String get workEmail;

  /// No description provided for @password.
  ///
  /// In ar, this message translates to:
  /// **'كلمة المرور'**
  String get password;

  /// No description provided for @showPassword.
  ///
  /// In ar, this message translates to:
  /// **'إظهار كلمة المرور'**
  String get showPassword;

  /// No description provided for @hidePassword.
  ///
  /// In ar, this message translates to:
  /// **'إخفاء كلمة المرور'**
  String get hidePassword;

  /// No description provided for @invalidEmail.
  ///
  /// In ar, this message translates to:
  /// **'أدخل بريد عمل صحيحاً.'**
  String get invalidEmail;

  /// No description provided for @passwordRequired.
  ///
  /// In ar, this message translates to:
  /// **'أدخل كلمة المرور.'**
  String get passwordRequired;

  /// No description provided for @signinAction.
  ///
  /// In ar, this message translates to:
  /// **'دخول'**
  String get signinAction;

  /// No description provided for @signingIn.
  ///
  /// In ar, this message translates to:
  /// **'جارٍ الدخول…'**
  String get signingIn;

  /// No description provided for @badCredentials.
  ///
  /// In ar, this message translates to:
  /// **'تحقّق من البريد وكلمة المرور ثم أعد المحاولة.'**
  String get badCredentials;

  /// No description provided for @emailUnconfirmed.
  ///
  /// In ar, this message translates to:
  /// **'أكّد بريدك الإلكتروني قبل الدخول.'**
  String get emailUnconfirmed;

  /// No description provided for @authExpired.
  ///
  /// In ar, this message translates to:
  /// **'انتهت الجلسة. سجّل الدخول مجدداً.'**
  String get authExpired;

  /// No description provided for @rateLimit.
  ///
  /// In ar, this message translates to:
  /// **'انتظر قليلاً قبل إعادة المحاولة.'**
  String get rateLimit;

  /// No description provided for @forbidden.
  ///
  /// In ar, this message translates to:
  /// **'تغيّرت صلاحياتك. حدّث الصفحة للتحقق من الصلاحية الحالية.'**
  String get forbidden;

  /// No description provided for @duplicate.
  ///
  /// In ar, this message translates to:
  /// **'هذا الرقم أو الرمز أو البريد مسجّل بالفعل. راجع السجل الموجود.'**
  String get duplicate;

  /// No description provided for @invalidValues.
  ///
  /// In ar, this message translates to:
  /// **'راجع الحقول المطلوبة والتواريخ والقيم المدخلة.'**
  String get invalidValues;

  /// No description provided for @lastAdmin.
  ///
  /// In ar, this message translates to:
  /// **'يجب أن يبقى للشركة مسؤول نشط مرتبط بحساب.'**
  String get lastAdmin;

  /// No description provided for @conflict.
  ///
  /// In ar, this message translates to:
  /// **'عدّل شخص آخر هذا السجل. راجع التغييرات قبل الحفظ.'**
  String get conflict;

  /// No description provided for @networkFailure.
  ///
  /// In ar, this message translates to:
  /// **'تعذّر إتمام الطلب. تحقّق من الاتصال وأعد المحاولة.'**
  String get networkFailure;

  /// No description provided for @sessionRefreshFailed.
  ///
  /// In ar, this message translates to:
  /// **'تعذّر تحديث الجلسة. تحقّق من الاتصال.'**
  String get sessionRefreshFailed;

  /// No description provided for @loadingWorkspace.
  ///
  /// In ar, this message translates to:
  /// **'جارٍ تحميل مساحة العمل'**
  String get loadingWorkspace;

  /// No description provided for @closePopup.
  ///
  /// In ar, this message translates to:
  /// **'إغلاق'**
  String get closePopup;

  /// No description provided for @orgRoleAdmin.
  ///
  /// In ar, this message translates to:
  /// **'مسؤول الشركة'**
  String get orgRoleAdmin;

  /// No description provided for @orgRoleManager.
  ///
  /// In ar, this message translates to:
  /// **'مدير'**
  String get orgRoleManager;

  /// No description provided for @orgRoleEmployee.
  ///
  /// In ar, this message translates to:
  /// **'موظف'**
  String get orgRoleEmployee;

  /// No description provided for @orgRoleViewer.
  ///
  /// In ar, this message translates to:
  /// **'للقراءة فقط'**
  String get orgRoleViewer;

  /// No description provided for @orgRequired.
  ///
  /// In ar, this message translates to:
  /// **'هذا الحقل مطلوب.'**
  String get orgRequired;

  /// No description provided for @orgCompany.
  ///
  /// In ar, this message translates to:
  /// **'بيانات الشركة'**
  String get orgCompany;

  /// No description provided for @orgCompanyCreated.
  ///
  /// In ar, this message translates to:
  /// **'أُضيفت الشركة.'**
  String get orgCompanyCreated;

  /// No description provided for @orgAddCompany.
  ///
  /// In ar, this message translates to:
  /// **'إضافة شركة'**
  String get orgAddCompany;

  /// No description provided for @orgCompanySaved.
  ///
  /// In ar, this message translates to:
  /// **'تم حفظ بيانات الشركة.'**
  String get orgCompanySaved;

  /// No description provided for @orgEditCompany.
  ///
  /// In ar, this message translates to:
  /// **'تعديل بيانات الشركة'**
  String get orgEditCompany;

  /// No description provided for @orgCompanyName.
  ///
  /// In ar, this message translates to:
  /// **'اسم الشركة'**
  String get orgCompanyName;

  /// No description provided for @orgCompanyCode.
  ///
  /// In ar, this message translates to:
  /// **'رمز الشركة'**
  String get orgCompanyCode;

  /// No description provided for @orgYourRole.
  ///
  /// In ar, this message translates to:
  /// **'دورك'**
  String get orgYourRole;

  /// No description provided for @orgEmployees.
  ///
  /// In ar, this message translates to:
  /// **'الموظفون'**
  String get orgEmployees;

  /// No description provided for @orgMembership.
  ///
  /// In ar, this message translates to:
  /// **'عضويتك'**
  String get orgMembership;

  /// No description provided for @orgAddEmployee.
  ///
  /// In ar, this message translates to:
  /// **'إضافة موظف'**
  String get orgAddEmployee;

  /// No description provided for @orgSearchEmployees.
  ///
  /// In ar, this message translates to:
  /// **'بحث في الموظفين'**
  String get orgSearchEmployees;

  /// No description provided for @orgNoResults.
  ///
  /// In ar, this message translates to:
  /// **'لا توجد نتائج مطابقة.'**
  String get orgNoResults;

  /// No description provided for @orgNoEmployees.
  ///
  /// In ar, this message translates to:
  /// **'لا يوجد موظفون.'**
  String get orgNoEmployees;

  /// No description provided for @orgMembershipUnavailable.
  ///
  /// In ar, this message translates to:
  /// **'تعذّر العثور على عضويتك.'**
  String get orgMembershipUnavailable;

  /// No description provided for @orgPermissions.
  ///
  /// In ar, this message translates to:
  /// **'الصلاحيات'**
  String get orgPermissions;

  /// No description provided for @orgRole.
  ///
  /// In ar, this message translates to:
  /// **'الدور'**
  String get orgRole;

  /// No description provided for @orgAccess.
  ///
  /// In ar, this message translates to:
  /// **'حالة العضوية'**
  String get orgAccess;

  /// No description provided for @orgActive.
  ///
  /// In ar, this message translates to:
  /// **'نشطة'**
  String get orgActive;

  /// No description provided for @orgInactive.
  ///
  /// In ar, this message translates to:
  /// **'موقوفة'**
  String get orgInactive;

  /// No description provided for @orgSave.
  ///
  /// In ar, this message translates to:
  /// **'حفظ التغييرات'**
  String get orgSave;

  /// No description provided for @orgConfirmAccess.
  ///
  /// In ar, this message translates to:
  /// **'تأكيد تغيير الصلاحيات'**
  String get orgConfirmAccess;

  /// No description provided for @orgCancel.
  ///
  /// In ar, this message translates to:
  /// **'إلغاء'**
  String get orgCancel;

  /// No description provided for @orgApply.
  ///
  /// In ar, this message translates to:
  /// **'تأكيد التغييرات'**
  String get orgApply;

  /// No description provided for @orgRestoreAccess.
  ///
  /// In ar, this message translates to:
  /// **'سيتمكن الموظف من الوصول إلى هذه الشركة مجدداً.'**
  String get orgRestoreAccess;

  /// No description provided for @orgRemoveAccess.
  ///
  /// In ar, this message translates to:
  /// **'سيتوقف وصول الموظف إلى هذه الشركة فوراً.'**
  String get orgRemoveAccess;

  /// No description provided for @orgEmployeeAdded.
  ///
  /// In ar, this message translates to:
  /// **'أُضيف الموظف.'**
  String get orgEmployeeAdded;

  /// No description provided for @orgEmployeeSaved.
  ///
  /// In ar, this message translates to:
  /// **'تم حفظ بيانات الموظف.'**
  String get orgEmployeeSaved;

  /// No description provided for @orgEditEmployee.
  ///
  /// In ar, this message translates to:
  /// **'تعديل بيانات الموظف'**
  String get orgEditEmployee;

  /// No description provided for @orgFullName.
  ///
  /// In ar, this message translates to:
  /// **'الاسم الكامل'**
  String get orgFullName;

  /// No description provided for @orgWorkEmail.
  ///
  /// In ar, this message translates to:
  /// **'بريد العمل'**
  String get orgWorkEmail;

  /// No description provided for @orgEmailHint.
  ///
  /// In ar, this message translates to:
  /// **'يستخدم الموظف هذا البريد لتسجيل الدخول.'**
  String get orgEmailHint;

  /// No description provided for @orgEmailInvalid.
  ///
  /// In ar, this message translates to:
  /// **'أدخل عنوان بريد إلكتروني صالحاً.'**
  String get orgEmailInvalid;

  /// No description provided for @orgCompanyAccess.
  ///
  /// In ar, this message translates to:
  /// **'الوصول إلى الشركة'**
  String get orgCompanyAccess;

  /// No description provided for @orgRecordUnavailable.
  ///
  /// In ar, this message translates to:
  /// **'لم يعد سجل هذا الموظف متاحاً.'**
  String get orgRecordUnavailable;

  /// No description provided for @orgReviewDraft.
  ///
  /// In ar, this message translates to:
  /// **'راجع القيم المدخلة أعلاه قبل الحفظ.'**
  String get orgReviewDraft;

  /// No description provided for @orgReview.
  ///
  /// In ar, this message translates to:
  /// **'مراجعة التغييرات'**
  String get orgReview;

  /// No description provided for @orgSaving.
  ///
  /// In ar, this message translates to:
  /// **'جارٍ الحفظ…'**
  String get orgSaving;

  /// No description provided for @orgUnassignedRole.
  ///
  /// In ar, this message translates to:
  /// **'دور غير محدد'**
  String get orgUnassignedRole;

  /// No description provided for @orgReadPermissions.
  ///
  /// In ar, this message translates to:
  /// **'الاطلاع على ملفات العقود وبيانات العضوية الشخصية.'**
  String get orgReadPermissions;

  /// No description provided for @orgAdminPermissions.
  ///
  /// In ar, this message translates to:
  /// **'إضافة الشركات وتعديل بياناتها وإدارة وصول الموظفين، والاطلاع على دليل الموظفين وإدارة عقود التركيبات.'**
  String get orgAdminPermissions;

  /// No description provided for @orgManagerPermissions.
  ///
  /// In ar, this message translates to:
  /// **'الاطلاع على دليل الموظفين وإدارة عقود التركيبات.'**
  String get orgManagerPermissions;

  /// No description provided for @orgEditEmployeeNamed.
  ///
  /// In ar, this message translates to:
  /// **'تعديل بيانات {name}'**
  String orgEditEmployeeNamed(String name);

  /// No description provided for @orgRoleChange.
  ///
  /// In ar, this message translates to:
  /// **'سيتغير الدور من «{previous}» إلى «{next}».'**
  String orgRoleChange(String previous, String next);

  /// No description provided for @orgEmployeeName.
  ///
  /// In ar, this message translates to:
  /// **'اسم الموظف'**
  String get orgEmployeeName;

  /// No description provided for @orgWorkspaceChanged.
  ///
  /// In ar, this message translates to:
  /// **'تغيّر الوصول إلى الشركة. أعد فتح النموذج من الشركة التي تريد تعديل بياناتها.'**
  String get orgWorkspaceChanged;

  /// No description provided for @orgClearSearch.
  ///
  /// In ar, this message translates to:
  /// **'مسح البحث'**
  String get orgClearSearch;

  /// No description provided for @orgCurrentValues.
  ///
  /// In ar, this message translates to:
  /// **'القيم المحفوظة حالياً'**
  String get orgCurrentValues;

  /// No description provided for @orgDiscardTitle.
  ///
  /// In ar, this message translates to:
  /// **'تجاهل التغييرات غير المحفوظة؟'**
  String get orgDiscardTitle;

  /// No description provided for @orgContinueEditing.
  ///
  /// In ar, this message translates to:
  /// **'متابعة التعديل'**
  String get orgContinueEditing;

  /// No description provided for @orgDiscard.
  ///
  /// In ar, this message translates to:
  /// **'تجاهل التغييرات'**
  String get orgDiscard;

  /// No description provided for @orgRetry.
  ///
  /// In ar, this message translates to:
  /// **'إعادة المحاولة'**
  String get orgRetry;

  /// No description provided for @scopePicker.
  ///
  /// In ar, this message translates to:
  /// **'اختيار عقد'**
  String get scopePicker;

  /// No description provided for @scopeCompany.
  ///
  /// In ar, this message translates to:
  /// **'مساحة الشركة'**
  String get scopeCompany;

  /// No description provided for @scopeDetails.
  ///
  /// In ar, this message translates to:
  /// **'بيانات العقد'**
  String get scopeDetails;

  /// No description provided for @scopeInstallation.
  ///
  /// In ar, this message translates to:
  /// **'سير التركيبات'**
  String get scopeInstallation;

  /// No description provided for @scopeUnavailable.
  ///
  /// In ar, this message translates to:
  /// **'تحقّق من رابط العقد أو اختر عقداً من مساحة الشركة.'**
  String get scopeUnavailable;

  /// No description provided for @flowSite.
  ///
  /// In ar, this message translates to:
  /// **'الموقع والقاعدة'**
  String get flowSite;

  /// No description provided for @flowSiteNote.
  ///
  /// In ar, this message translates to:
  /// **'حدّد نقطة التركيب والقطاع والمقاول، وتحقّق من وجود القاعدة وصلاحيتها. سجّل سبب أي عائق.'**
  String get flowSiteNote;

  /// No description provided for @flowInstall.
  ///
  /// In ar, this message translates to:
  /// **'التجهيز والتركيب والكهرباء'**
  String get flowInstall;

  /// No description provided for @flowInstallNote.
  ///
  /// In ar, this message translates to:
  /// **'لكل مرحلة تاريخ تنفيذ مستقل. بعد التركيب الميكانيكي يمكن أن يظل الجهاز في انتظار توصيل الكهرباء.'**
  String get flowInstallNote;

  /// No description provided for @flowInspect.
  ///
  /// In ar, this message translates to:
  /// **'الفحوص والاختبارات'**
  String get flowInspect;

  /// No description provided for @flowInspectNote.
  ///
  /// In ar, this message translates to:
  /// **'تابع فحوص UG وZimmatic ومستقبل مصر حسب تاريخ حدوثها، والاختبار الجاف والمائي مع المشرف والمستند.'**
  String get flowInspectNote;

  /// No description provided for @flowAccept.
  ///
  /// In ar, this message translates to:
  /// **'التسليم النهائي'**
  String get flowAccept;

  /// No description provided for @flowAcceptNote.
  ///
  /// In ar, this message translates to:
  /// **'يُحسب الجهاز مسلّماً بعد التحقق من محضر مستقبل مصر الموقّع ومطابقة رقم الجهاز.'**
  String get flowAcceptNote;

  /// No description provided for @shSettings.
  ///
  /// In ar, this message translates to:
  /// **'الإعدادات'**
  String get shSettings;

  /// No description provided for @shBackToSettings.
  ///
  /// In ar, this message translates to:
  /// **'العودة إلى الإعدادات'**
  String get shBackToSettings;

  /// No description provided for @shOverview.
  ///
  /// In ar, this message translates to:
  /// **'الملخص التنفيذي'**
  String get shOverview;

  /// No description provided for @shCompany.
  ///
  /// In ar, this message translates to:
  /// **'بيانات الشركة'**
  String get shCompany;

  /// No description provided for @shContracts.
  ///
  /// In ar, this message translates to:
  /// **'العقود'**
  String get shContracts;

  /// No description provided for @shEmployees.
  ///
  /// In ar, this message translates to:
  /// **'الموظفون'**
  String get shEmployees;

  /// No description provided for @shMembership.
  ///
  /// In ar, this message translates to:
  /// **'عضويتي'**
  String get shMembership;

  /// No description provided for @shPermissions.
  ///
  /// In ar, this message translates to:
  /// **'الصلاحيات'**
  String get shPermissions;

  /// No description provided for @shMenu.
  ///
  /// In ar, this message translates to:
  /// **'القائمة'**
  String get shMenu;

  /// No description provided for @shSwitchCompany.
  ///
  /// In ar, this message translates to:
  /// **'تبديل الشركة'**
  String get shSwitchCompany;

  /// No description provided for @shSignOut.
  ///
  /// In ar, this message translates to:
  /// **'تسجيل الخروج'**
  String get shSignOut;

  /// No description provided for @shRefresh.
  ///
  /// In ar, this message translates to:
  /// **'تحديث البيانات'**
  String get shRefresh;

  /// No description provided for @shRetry.
  ///
  /// In ar, this message translates to:
  /// **'إعادة المحاولة'**
  String get shRetry;

  /// No description provided for @shRefreshError.
  ///
  /// In ar, this message translates to:
  /// **'تعذّر تحديث البيانات'**
  String get shRefreshError;

  /// No description provided for @shPeriodLabel.
  ///
  /// In ar, this message translates to:
  /// **'الفترة'**
  String get shPeriodLabel;

  /// No description provided for @shPeriodAll.
  ///
  /// In ar, this message translates to:
  /// **'كل التواريخ'**
  String get shPeriodAll;

  /// No description provided for @shLastUpdatedLabel.
  ///
  /// In ar, this message translates to:
  /// **'آخر تحديث'**
  String get shLastUpdatedLabel;

  /// No description provided for @shDateAndTime.
  ///
  /// In ar, this message translates to:
  /// **'{date} · {time}'**
  String shDateAndTime(String date, String time);

  /// No description provided for @shActiveContracts.
  ///
  /// In ar, this message translates to:
  /// **'العقود النشطة'**
  String get shActiveContracts;

  /// No description provided for @shDraftContracts.
  ///
  /// In ar, this message translates to:
  /// **'مسودات العقود'**
  String get shDraftContracts;

  /// No description provided for @shOpenRegister.
  ///
  /// In ar, this message translates to:
  /// **'عرض العقود'**
  String get shOpenRegister;

  /// No description provided for @ctrStartDateFilter.
  ///
  /// In ar, this message translates to:
  /// **'تصفية بتاريخ البدء'**
  String get ctrStartDateFilter;

  /// No description provided for @ctrStartFrom.
  ///
  /// In ar, this message translates to:
  /// **'تاريخ البدء من'**
  String get ctrStartFrom;

  /// No description provided for @ctrStartTo.
  ///
  /// In ar, this message translates to:
  /// **'تاريخ البدء إلى'**
  String get ctrStartTo;

  /// No description provided for @ctrApplyDateFilter.
  ///
  /// In ar, this message translates to:
  /// **'تطبيق التصفية'**
  String get ctrApplyDateFilter;

  /// No description provided for @ctrClearDateFilter.
  ///
  /// In ar, this message translates to:
  /// **'مسح تصفية التاريخ'**
  String get ctrClearDateFilter;

  /// No description provided for @ctrInvalidDateRange.
  ///
  /// In ar, this message translates to:
  /// **'تاريخ نهاية النطاق يسبق بدايته.'**
  String get ctrInvalidDateRange;

  /// No description provided for @ctrStartFromValue.
  ///
  /// In ar, this message translates to:
  /// **'من {date}'**
  String ctrStartFromValue(String date);

  /// No description provided for @ctrStartToValue.
  ///
  /// In ar, this message translates to:
  /// **'إلى {date}'**
  String ctrStartToValue(String date);

  /// No description provided for @ctrDueDateFilter.
  ///
  /// In ar, this message translates to:
  /// **'تصفية بتاريخ الاستحقاق'**
  String get ctrDueDateFilter;

  /// No description provided for @ctrEventDateFilter.
  ///
  /// In ar, this message translates to:
  /// **'تصفية بتاريخ الحدث'**
  String get ctrEventDateFilter;

  /// No description provided for @ctrRangeFrom.
  ///
  /// In ar, this message translates to:
  /// **'من تاريخ'**
  String get ctrRangeFrom;

  /// No description provided for @ctrRangeTo.
  ///
  /// In ar, this message translates to:
  /// **'إلى تاريخ'**
  String get ctrRangeTo;

  /// No description provided for @ctrSearchGoals.
  ///
  /// In ar, this message translates to:
  /// **'بحث في الأهداف'**
  String get ctrSearchGoals;

  /// No description provided for @ctrSearchHistory.
  ///
  /// In ar, this message translates to:
  /// **'بحث في سجل العقد'**
  String get ctrSearchHistory;

  /// No description provided for @ctrNoSectionResults.
  ///
  /// In ar, this message translates to:
  /// **'لا توجد نتائج مطابقة.'**
  String get ctrNoSectionResults;

  /// No description provided for @wsCompanySearch.
  ///
  /// In ar, this message translates to:
  /// **'بحث بالاسم أو رمز الشركة'**
  String get wsCompanySearch;

  /// No description provided for @wsNoCompanies.
  ///
  /// In ar, this message translates to:
  /// **'لا توجد شركات مطابقة'**
  String get wsNoCompanies;

  /// No description provided for @wsPrevious.
  ///
  /// In ar, this message translates to:
  /// **'الصفحة السابقة'**
  String get wsPrevious;

  /// No description provided for @wsNext.
  ///
  /// In ar, this message translates to:
  /// **'الصفحة التالية'**
  String get wsNext;

  /// No description provided for @wsUpdated.
  ///
  /// In ar, this message translates to:
  /// **'تم تحديث البيانات'**
  String get wsUpdated;

  /// No description provided for @wsPage.
  ///
  /// In ar, this message translates to:
  /// **'الصفحة {page} من {pages}'**
  String wsPage(String page, String pages);

  /// No description provided for @draftChecking.
  ///
  /// In ar, this message translates to:
  /// **'جارٍ التحقق من المسودة المحلية'**
  String get draftChecking;

  /// No description provided for @draftLocallySaved.
  ///
  /// In ar, this message translates to:
  /// **'حُفظت المسودة على هذا الجهاز'**
  String get draftLocallySaved;

  /// No description provided for @draftLocallyRestored.
  ///
  /// In ar, this message translates to:
  /// **'استُعيدت مسودة من هذا الجهاز'**
  String get draftLocallyRestored;

  /// No description provided for @draftLocalUnavailable.
  ///
  /// In ar, this message translates to:
  /// **'تعذّر حفظ المسودة على هذا الجهاز'**
  String get draftLocalUnavailable;

  /// No description provided for @draftLocalClearFailed.
  ///
  /// In ar, this message translates to:
  /// **'تعذّر حذف المسودة من هذا الجهاز'**
  String get draftLocalClearFailed;

  /// No description provided for @draftCloseQuestion.
  ///
  /// In ar, this message translates to:
  /// **'إغلاق النموذج؟'**
  String get draftCloseQuestion;

  /// No description provided for @draftKeepLocal.
  ///
  /// In ar, this message translates to:
  /// **'الاحتفاظ بالمسودة على هذا الجهاز'**
  String get draftKeepLocal;

  /// No description provided for @orgSearchHint.
  ///
  /// In ar, this message translates to:
  /// **'الاسم أو البريد'**
  String get orgSearchHint;

  /// No description provided for @orgAllRoles.
  ///
  /// In ar, this message translates to:
  /// **'كل الأدوار'**
  String get orgAllRoles;

  /// No description provided for @orgAllMemberships.
  ///
  /// In ar, this message translates to:
  /// **'كل العضويات'**
  String get orgAllMemberships;

  /// No description provided for @orgClearFilters.
  ///
  /// In ar, this message translates to:
  /// **'مسح التصفيات'**
  String get orgClearFilters;

  /// No description provided for @orgEmployeesLoading.
  ///
  /// In ar, this message translates to:
  /// **'جارٍ تحميل الموظفين'**
  String get orgEmployeesLoading;

  /// No description provided for @orgEmployeesLoadError.
  ///
  /// In ar, this message translates to:
  /// **'تعذّر تحميل الموظفين.'**
  String get orgEmployeesLoadError;

  /// No description provided for @orgCreatedFrom.
  ///
  /// In ar, this message translates to:
  /// **'أُضيف من تاريخ'**
  String get orgCreatedFrom;

  /// No description provided for @orgCreatedTo.
  ///
  /// In ar, this message translates to:
  /// **'أُضيف حتى تاريخ'**
  String get orgCreatedTo;

  /// No description provided for @orgDateFilterValue.
  ///
  /// In ar, this message translates to:
  /// **'{label} · {date}'**
  String orgDateFilterValue(String label, String date);

  /// No description provided for @orgEmployeeCount.
  ///
  /// In ar, this message translates to:
  /// **'عدد الموظفين {count}'**
  String orgEmployeeCount(String count);

  /// No description provided for @orgApplyFilter.
  ///
  /// In ar, this message translates to:
  /// **'تطبيق'**
  String get orgApplyFilter;

  /// No description provided for @orgKeepLocalDraft.
  ///
  /// In ar, this message translates to:
  /// **'الاحتفاظ بالمسودة والإغلاق'**
  String get orgKeepLocalDraft;

  /// No description provided for @orgLocalDraftRestored.
  ///
  /// In ar, this message translates to:
  /// **'استُعيدت المسودة من هذا الجهاز.'**
  String get orgLocalDraftRestored;

  /// No description provided for @orgLocalDraftSaved.
  ///
  /// In ar, this message translates to:
  /// **'حُفظت المسودة على هذا الجهاز.'**
  String get orgLocalDraftSaved;

  /// No description provided for @orgLocalDraftUnavailable.
  ///
  /// In ar, this message translates to:
  /// **'تعذّر حفظ المسودة على هذا الجهاز.'**
  String get orgLocalDraftUnavailable;
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['ar', 'en'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'ar':
      return AppLocalizationsAr();
    case 'en':
      return AppLocalizationsEn();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
