part of 'finance.dart';

// Read the mounted form, never a hidden register. Payload builders are pure:
// the guide can run exactly the same local checks as Save without doing I/O.
extension _FinanceGuidance on _FinancePageState {
  GuideSnapshot _readGuide() {
    final wait = bi(
      'Wait for the current request to finish.',
      'انتظر اكتمال الطلب الحالي.',
    );
    final home = bi('Home', 'الرئيسية');
    final pageState = _areaKey.currentState;
    final area = pageState is _OperationsState
        ? pageState.editorKey.currentState ?? pageState
        : pageState;
    final working = switch (area) {
      _PayablesState s => s.busy,
      _ReceivablesState s => s.busy,
      _OperationsState s => s.busy,
      _ => false,
    };
    if (busy || working) return guide('AgroNova', step: wait);
    if (page == _Page.inventory && area is _InventoryState) {
      if (area.widget.registerOpen) {
        final assets = widget.webPath == PageLinks.assets;
        return dialogGuidance ??
            guide(
              assets ? _assetRegisterLabel : bi('Item register', 'سجل الأصناف'),
              topic: !assets
                  ? GuideTopic.inventoryItem
                  : _hasAssetRegister
                  ? GuideTopic.assetAccounting
                  : GuideTopic.companyAssets,
              scope: widget.webPath,
            );
      }
      return dialogGuidance ??
          guide(
            area.area.label,
            topic: switch (area.area) {
              _StockArea.mine => GuideTopic.inventoryItem,
              _StockArea.stores => GuideTopic.warehouse,
              _StockArea.transfers => GuideTopic.stockTransfer,
            },
            scope: (area.area, area.tab),
            step: area.busy
                ? wait
                : area.error.isNotEmpty
                ? bi(
                    'Check the inventory message and refresh before continuing.',
                    'راجع رسالة المخزون وحدّث الصفحة قبل المتابعة.',
                  )
                : area.area == _StockArea.stores
                ? bi(
                    'Create your warehouse, open the first INV period and activate it. Assign storekeepers under Assign access.',
                    'أنشئ المخزن وافتح أول فترة مخزون وفعّله، ثم حدد صلاحيات أمناء المخزن.',
                  )
                : area.area == _StockArea.transfers
                ? bi(
                    'Request a transfer, approve, pick and ship. A different employee receives at the destination. Missing units remain in transit.',
                    'اطلب التحويل ثم اعتمد وجهّز واشحن. يستلم موظف آخر بالمخزن المستلم ويبقى العجز بالطريق.',
                  )
                : bi(
                    'Select an active store and an approved item. Receive a purchase order or record the opening balance. Use Transactions for approvals and returns.',
                    'حدد مخزناً نشطاً وصنفاً معتمداً. استلم أمر الشراء أو سجل رصيد أول المدة. راجع الاعتمادات والمرتجعات في المستندات.',
                  ),
          );
    }
    final areaError = switch (area) {
      _PayablesState s => s.error,
      _ReceivablesState s => s.error,
      _OperationsState s => s.error,
      _ => '',
    };
    if (error.isNotEmpty || areaError.isNotEmpty) {
      return guide(
        'AgroNova',
        step: bi(
          'Check the message on the page. I can’t verify the latest saved state.',
          'راجع رسالة الصفحة. لا أستطيع تأكيد آخر حالة محفوظة.',
        ),
      );
    }
    if (page == _Page.home) {
      if (widget.settingsBuilder != null)
        return guide(bi('Settings', 'الإعدادات'), topic: GuideTopic.settings);
      return guide(
        '$home · ${ui(_tabs[module] ?? module)}',
        step: bi(
          'Search for a task or select an app below.',
          'ابحث عن مهمة أو اختر تطبيقًا من الصفحة.',
        ),
        scope: module,
        suggestCheck: false,
        topic: switch (module) {
          'AP' => GuideTopic.apInvoice,
          'AR' => GuideTopic.arInvoice,
          'CM' => GuideTopic.banks,
          'FA' => GuideTopic.companyAssets,
          'الشركة' => GuideTopic.employees,
          'الموقع' => GuideTopic.attendance,
          'المشروعات' => GuideTopic.contracts,
          'PO' => GuideTopic.requisition,
          'GL' => GuideTopic.journal,
          'INV' => GuideTopic.inventoryItem,
          _ => GuideTopic.proposal,
        },
      );
    }
    if (page == _Page.operations && area is _OperationsState)
      return area._operationsGuide();
    if (page == _Page.payables && area is _PayablesState)
      return area._apGuide();
    if (page == _Page.receivables && area is _ReceivablesState)
      return area._arGuide();
    if (page == _Page.periods) {
      return guide(
        '$periodModule · ${ui("الفترات المحاسبية")}',
        topic: GuideTopic.periods,
        step: !widget.admin
            ? bi(
                'Period changes require an administrator.',
                'تغيير الفترات يتطلب مسؤولاً.',
              )
            : _periodsFor(periodModule).isEmpty
            ? bi(
                'Check the first period for this module before opening it.',
                'راجع أول فترة لهذه الوحدة قبل فتحها.',
              )
            : bi(
                'Review the open months in the selected module before making a change.',
                'راجع الشهور المفتوحة للوحدة المختارة قبل التعديل.',
              ),
      );
    }
    final editor = _editorKey.currentState;
    if (page == _Page.editor && editor != null) {
      final title = bi('Journal entry', 'إدخال قيد');
      final issue = _formIssue(() => editor._journalPayload(false, false));
      return guide(
        title,
        topic: GuideTopic.periods,
        scope: editor.widget.source,
        step:
            issue ??
            (!editor.opened
                ? bi(
                    'The selected period is not open for this source. Review Accounting periods before posting.',
                    'الفترة المختارة غير مفتوحة لهذا المصدر. راجع الفترات المحاسبية قبل الترحيل.',
                  )
                : bi(
                    'The debit and credit totals agree. Review the accounts before saving.',
                    'إجمالي المدين يساوي إجمالي الدائن. راجع الحسابات قبل الحفظ.',
                  )),
      );
    }
    if (page == _Page.detail && current != null) {
      final r = current!, d = r['document'];
      return guide(
        ui('تفاصيل القيد'),
        topic: GuideTopic.journal,
        scope: r['id'],
        step: r['status'] == 'final'
            ? bi(
                'The loaded journal is already posted.',
                'القيد المعروض مرحّل بالفعل.',
              )
            : r['status'] != 'draft'
            ? null
            : usesDisabled(config, d['lines'])
            ? ui(_messages['disabled_segment']!)
            : !_isOpen(d['source'], d['day'].substring(0, 7))
            ? bi(
                'Check Accounting periods for the journal source. Its period is not open.',
                'راجع الفترات المحاسبية لمصدر القيد. الفترة غير مفتوحة.',
              )
            : bi(
                'This journal is a draft. Final posting requires administrator access and confirmation.',
                'هذا القيد مسودة. الترحيل النهائي يتطلب صلاحية المسؤول والتأكيد.',
              ),
      );
    }
    if (page == _Page.register)
      return guide(
        ui('مراجعة القيود'),
        topic: GuideTopic.journal,
        step: GuideTopic.journal.instructions,
      );
    return switch (page) {
      _Page.setup => guide(ui('الهيكل المالي'), topic: GuideTopic.financeSetup),
      _Page.exchangeRates => guide(_fxTitle, topic: GuideTopic.exchange),
      _Page.balance => guide(
        ui('ميزان المراجعة'),
        topic: GuideTopic.trialBalance,
      ),
      _ => guide(ui('المالية'), topic: GuideTopic.search),
    };
  }
}

String? _formIssue(Data Function() check) {
  try {
    check();
    return null;
  } on FormatException catch (e) {
    return ui(e.message);
  }
}

extension _ApGuidance on _PayablesState {
  GuideSnapshot _apGuide() {
    if (posting)
      return guide('AP · ${ui(_postingTitle)}', topic: GuideTopic.journal);
    final title = 'AP · ${ui("الفواتير")}';
    if (view == _ApView.invoice) {
      final issue = active.isEmpty
          ? bi(
              'Create or activate a supplier before entering the invoice.',
              'أنشئ مورداً أو فعّل مورداً أولاً.',
            )
          : supplier == null
          ? bi('Select an active supplier.', 'اختر مورداً نشطاً.')
          : body['unit'] == ''
          ? bi('Select a business unit.', 'اختر وحدة الأعمال.')
          : body['number'].trim() == ''
          ? bi('Enter the invoice number.', 'أدخل رقم الفاتورة.')
          : body['description'].trim() == ''
          ? bi('Enter the invoice description.', 'أدخل وصف الفاتورة.')
          : _formIssue(_invoicePayload);
      return guide(
        title,
        scope: (view, current?['id']),
        topic: GuideTopic.apInvoice,
        step:
            issue ??
            bi(
              'Local checks passed. Choose Invoice Actions → Save and review. Submission for approval is a separate step.',
              'اكتملت الفحوص المحلية. اختر إجراءات الفاتورة ← حفظ ومراجعة. الإرسال للاعتماد خطوة منفصلة.',
            ),
      );
    }
    if (view == _ApView.detail && current != null) {
      final row = current!;
      return guide(
        title,
        scope: (view, row['id'], row['version']),
        topic: GuideTopic.apInvoice,
        step: switch (row['state']) {
          'draft' || 'submitted' when _supplierChanged => ui(
            _messages['supplier_changed']!,
          ),
          'draft' => bi(
            'This is a draft. Check distributions and taxes, then submit for approval.',
            'الفاتورة مسودة. راجع التوزيعات والضرائب ثم أرسلها للاعتماد.',
          ),
          'submitted' =>
            widget.admin
                ? bi(
                    'Awaiting your review. Check the invoice before approval or return it for editing.',
                    'بانتظار المراجعة. تحقق من الفاتورة قبل الاعتماد أو أعدها للتعديل.',
                  )
                : bi(
                    'Waiting for administrator approval.',
                    'بانتظار اعتماد المسؤول.',
                  ),
          'approved' when row['journal_status'] == 'draft' => bi(
            'The invoice is approved. Its linked journal still awaits final posting.',
            'الفاتورة معتمدة والقيد المرتبط بها ينتظر الترحيل النهائي.',
          ),
          'approved' when row['journal_status'] == 'final' => bi(
            'The linked journal is posted. You can review it from Invoice Actions.',
            'القيد المرتبط مرحّل. يمكنك مراجعته من إجراءات الفاتورة.',
          ),
          _ => null,
        },
      );
    }
    if (view == _ApView.invoices)
      return guide(
        title,
        topic: GuideTopic.apInvoice,
        step: bi(
          'Open the invoice number to check its current approval and journal status.',
          'افتح رقم الفاتورة لمراجعة حالة الاعتماد والقيد.',
        ),
      );
    return guide(
      view == _ApView.payments ? ui('المدفوعات') : ui('الموردون'),
      scope: view,
    );
  }
}

extension _ArGuidance on _ReceivablesState {
  GuideSnapshot _arGuide() {
    if (view == _ArView.posting)
      return guide('AR · ${ui(_postingTitle)}', topic: GuideTopic.journal);
    final screen = 'AR · ${ui(_arTitles[view] ?? "")}';
    if (page == _ArPage.entry && ready) {
      final issue = selected == null
          ? bi('Select an active customer.', 'اختر عميلاً نشطاً.')
          : form['number'].trim() == ''
          ? bi('Enter the transaction number.', 'أدخل رقم المعاملة.')
          : _formIssue(_documentPayload);
      return guide(
        screen,
        scope: (page, form['kind'], current?['id']),
        topic: GuideTopic.arInvoice,
        step:
            issue ??
            bi(
              'Local checks passed. Save the draft, then review the transaction before completion.',
              'اكتملت الفحوص المحلية. احفظ المسودة ثم راجع المعاملة قبل إكمالها.',
            ),
      );
    }
    if (page == _ArPage.detail && current?['kind'] == 'invoice') {
      final linked = projectOrigin(record) != null;
      return guide(
        screen,
        scope: (page, record['id'], record['version']),
        topic: done(record) ? GuideTopic.balances : GuideTopic.arInvoice,
        step: done(record)
            ? bi(
                'This invoice is complete. Use Actions → View Accounting to check journal posting, or View Balance Details to review the outstanding balance.',
                'هذه الفاتورة مكتملة. من الإجراءات اختر عرض القيود المحاسبية للتحقق من الترحيل أو عرض تفاصيل الأرصدة لمراجعة المتبقي.',
              )
            : linked
            ? bi(
                'This draft came from Projects. An administrator completes it in Projects → Financial proposals → Complete invoice.',
                'المسودة من المشاريع. يكملها المسؤول من المشاريع ← المقترحات المالية ← إكمال الفاتورة.',
              )
            : widget.admin
            ? bi(
                'Review this manual draft, then choose Complete transaction to create the draft journal.',
                'راجع المسودة اليدوية ثم اختر إكمال المعاملة لإنشاء مسودة القيد.',
              )
            : bi(
                'This manual draft requires an administrator to complete it.',
                'يتطلب إكمال هذه المسودة اليدوية مسؤولاً.',
              ),
      );
    }
    return guide(
      screen,
      scope: page,
      topic: view == _ArView.revenue
          ? GuideTopic.recognition
          : GuideTopic.arInvoice,
      step: view == _ArView.billing && page == _ArPage.list
          ? bi(
              'Open a transaction number to check the source and the next step.',
              'افتح رقم المعاملة للتحقق من المصدر والخطوة التالية.',
            )
          : null,
    );
  }
}

extension _OperationGuidance on _OperationsState {
  // Show the next visible requirement. Never infer that the server has
  // accepted the form or that a financial posting is permitted.
  String? _entryStep() {
    bool blank(String key) => (fields[key]?.toString().trim() ?? '').isEmpty;
    final reference = bi('Enter a reference.', 'أدخل المرجع.');
    final description = bi('Enter a description.', 'أدخل الوصف.');
    final review = bi(
      'Review the details before saving. Final validation happens on the server.',
      'راجع البيانات قبل الحفظ. يتم التحقق النهائي على الخادم.',
    );
    switch (form) {
      case 'category':
        if (blank('code')) return reference;
        if (blank('description')) return description;
        return assetLifeIssue ??
            bi(
              'Check the category accounts. Assets use this life unless you override it before posting.',
              'راجع حسابات الفئة. تستخدم الأصول عمر الفئة ما لم تعدّله للأصل قبل الترحيل.',
            );
      case 'institution':
      case 'branch':
      case 'bank':
      case 'bank_details':
        if (form != 'institution' && blank('institution')) {
          return bi('Select the bank first.', 'اختر البنك أولاً.');
        }
        if ((form == 'bank' || form == 'bank_details') && blank('branchCode')) {
          return bi('Select the bank branch.', 'اختر فرع البنك.');
        }
        if (form != 'bank_details' && (blank('code') || blank('description'))) {
          return bi('Enter the code and name.', 'أدخل الرمز والاسم.');
        }
        if (form == 'bank' && (blank('unit') || blank('account'))) {
          return bi(
            'Check the business unit and choose the cash account in GL.',
            'راجع وحدة الأعمال واختر حساب النقدية في الأستاذ العام.',
          );
        }
        return _formIssue(payload) ?? review;
      case 'cash':
        if (blank('code')) return reference;
        if (blank('description')) return description;
        if (blank('amount')) return bi('Enter the amount.', 'أدخل المبلغ.');
        if (fields['action'] == 'transfer') {
          if (blank('target')) {
            return bi(
              'Select the receiving account.',
              'اختر الحساب المحول إليه.',
            );
          }
        } else if (blank('offset')) {
          return bi('Select the offset account.', 'اختر الحساب المقابل.');
        }
        return _formIssue(payload) ??
            bi(
              'Review the date and amount. Saving creates a draft journal and sends no bank instructions.',
              'راجع التاريخ والمبلغ. ينشئ الحفظ مسودة قيد ولا يرسل تعليمات إلى البنك.',
            );
      case 'statement':
      case 'manual_statement':
      case 'upload':
        if (form != 'upload') {
          if (blank('code')) return reference;
          if (blank('opening') || blank('closing')) {
            return bi(
              'Enter the statement’s opening and closing balances.',
              'أدخل الرصيد الافتتاحي والختامي للكشف.',
            );
          }
        }
        if (upload.isEmpty) {
          return form == 'manual_statement'
              ? bi('Add a statement line.', 'أضف سطراً إلى الكشف.')
              : bi(
                  'Load the completed Excel template.',
                  'حمّل قالب Excel بعد تعبئته.',
                );
        }
        return _formIssue(payload) ??
            bi(
              'Check the lines and their totals before confirming.',
              'راجع السطور وإجمالياتها قبل التأكيد.',
            );
      case 'prepare':
      case 'add':
        if (blank('description')) return description;
        if (blank('cost') || blank('units')) {
          return bi('Check cost and units.', 'راجع التكلفة والوحدات.');
        }
        if (blank('category'))
          return bi('Specify the asset category.', 'حدّد فئة الأصل.');
        if (blank('location'))
          return bi('Enter the asset location.', 'أدخل موقع الأصل.');
        if (assetLifeIssue != null) return assetLifeIssue;
        return _formIssue(payload) ??
            bi(
              'Review the queue, service date and depreciation account. Posting is a separate action.',
              'راجع قائمة الانتظار وتاريخ بدء الخدمة وحساب الإهلاك. الترحيل خطوة منفصلة.',
            );
      default:
        return null;
    }
  }

  GuideSnapshot _operationsGuide() {
    if (view == 'repairs') {
      return guide(
        opLabel(form.isEmpty ? view : form),
        scope: (form, incident, analysis),
        topic: GuideTopic.repairs,
        step: switch (form) {
          'repair_create' => bi(
            'Choose a posted asset and check the driver, fault and odometer. Saving a report creates no journal.',
            'اختر أصلاً مرحّلاً وراجع صاحب العهدة والعطل والعداد. لا ينشئ البلاغ قيداً.',
          ),
          'repair_send' => bi(
            'Attach the document and enter a unique service reference. Send to AP creates an inbox request only.',
            'أرفق المستند وأدخل مرجع خدمة فريداً. الإرسال ينشئ إشعاراً فقط.',
          ),
          '' when incident != null => bi(
            'Use Create purchase requisition for an order, or Direct invoice if there is no order. Use one route per cost.',
            'أنشئ طلب شراء أو اختر فاتورة مباشرة عند عدم وجود أمر. استخدم مساراً واحداً لكل تكلفة.',
          ),
          '' when analysis => bi(
            'Compare verified readings for both dates. Only final expenses count in actual cost.',
            'راجع قراءات تاريخي الفترة. التكلفة الفعلية تشمل المصروفات المرحلة نهائياً فقط.',
          ),
          _ => null,
        },
      );
    }
    final topic = switch (view) {
      'pr' => GuideTopic.requisition,
      'order' => GuideTopic.order,
      'receipt' => GuideTopic.receipt,
      'bank_setup' => GuideTopic.banks,
      'book' || 'category' => GuideTopic.assetBook,
      'asset' || 'inquiry' => GuideTopic.assetPosting,
      'source' => GuideTopic.assets,
      'move' => GuideTopic.assetMove,
      _ => fa ? GuideTopic.assetAccounting : GuideTopic.reconciliation,
    };
    String? step;
    if (purchasing && form.isNotEmpty) {
      step =
          purchaseIssue ??
          _formIssue(payload) ??
          (form == 'receive'
              ? bi(
                  'Review the receipt date and units. Saving creates a draft journal.',
                  'راجع تاريخ الاستلام والوحدات. ينشئ الحفظ مسودة قيد.',
                )
              : bi(
                  'Local checks passed. Review the details and choose Save and close.',
                  'اكتملت الفحوص المحلية. راجع البيانات واختر حفظ وإغلاق.',
                ));
    } else if (purchasing) {
      final item = purchaseDetail == null
          ? null
          : rows(view).where((r) => r['id'] == purchaseDetail).firstOrNull;
      if (item != null && view == 'receipt') {
        step = item['state'] == 'transferred'
            ? bi(
                'This receipt was transferred to Mass Additions.',
                'نُقل هذا الاستلام إلى الإضافات المجمعة.',
              )
            : item['journal_status'] == 'draft'
            ? bi(
                'The receipt journal is a draft. An administrator must review it before final posting.',
                'قيد الاستلام مسودة. على المسؤول مراجعته قبل الترحيل النهائي.',
              )
            : item['body']['type'] == 'service'
            ? bi(
                'A service receipt does not transfer to Mass Additions.',
                'استلام الخدمة لا ينتقل إلى الإضافات المجمعة.',
              )
            : GuideTopic.assets.instructions;
      } else if (item != null && item['state'] == 'open') {
        step = view == 'pr'
            ? GuideTopic.order.instructions
            : GuideTopic.receipt.instructions;
      } else {
        step = bi(
          'Select a reference to check the saved details. Use the row action to continue.',
          'اختر المرجع لمراجعة التفاصيل المحفوظة. استخدم إجراء السطر للمتابعة.',
        );
      }
    } else if (form == 'book') {
      step =
          bookIssue() ??
          (missingBookFields.isNotEmpty
              ? bi(
                  'Before activation, complete ${missingBookFields.first}.',
                  'قبل التفعيل أكمل ${missingBookFields.first}.',
                )
              : bi(
                  'Review the ledger, currency and accounts before confirming activation.',
                  'راجع الدفتر والعملة والحسابات قبل تأكيد التفعيل.',
                ));
    } else if (fa &&
        scope.isNotEmpty &&
        assetCategories.isEmpty &&
        (migrating || ['add', 'upload', 'prepare'].contains(form))) {
      step = bi(
        'An administrator must create a category for this book and set its default useful life.',
        'يجب أن ينشئ المسؤول فئة لهذا الدفتر ويحدد عمرها الإنتاجي الافتراضي.',
      );
    } else if (migrating) {
      step = migrationReview?['local'] == true
          ? bi(
              'This is a calculation preview. The database update is required before checking periods and importing.',
              'هذه معاينة حسابية. يلزم تحديث قاعدة البيانات قبل فحص الفترات والاستيراد.',
            )
          : migrationReview != null
          ? bi(
              'Compare the monthly charges and opening reserve with the old register. Approving imports the history and creates only the indicated drafts.',
              'طابق الأشهر ومجمع الإهلاك مع السجل القديم. يستورد الاعتماد السجل ويُنشئ المسودات الموضحة فقط.',
            )
          : bi(
              'Select a category and override its life if needed. Enter original dates, cost, residual and first live month. Preview before importing. Select drafts only for history missing from GL.',
              'اختر فئة وعدّل عمر الأصل عند الحاجة. أدخل التواريخ الأصلية والتكلفة والقيمة التخريدية وأول شهر للتشغيل. عاين الإهلاك وحدد المسودات فقط للأرصدة غير المحمّلة بالأستاذ.',
            );
    } else if (fa && scope.isEmpty && view != 'book') {
      step = GuideTopic.assetBook.instructions;
    } else if (form.isNotEmpty) {
      step = _entryStep();
    } else if (fa && view == 'category') {
      step = admin
          ? bi(
              'Choose the book, find the category and select Edit. Update the description, default life or accounts, then select Save and close. Posted assets keep their existing values.',
              'اختر الدفتر وابحث عن الفئة واضغط «تعديل». عدّل الوصف أو العمر الافتراضي أو الحسابات ثم اختر «حفظ وإغلاق». تظل قيم الأصول المرحلة كما هي.',
            )
          : bi(
              'Select a book to review its categories. A company administrator can edit the defaults.',
              'اختر الدفتر لمراجعة فئاته. يمكن لمسؤول الشركة تعديل الإعدادات الافتراضية.',
            );
    } else if (fa && view == 'asset') {
      step = bi(
        'Review the pending entries in this book. For equipment already recorded by the warehouse, choose Accounting on its row in the Asset register.',
        'راجع الإضافات المعلقة في هذا الدفتر. للأجهزة التي سجّلها المخزن، اختر «المحاسبة» من صف الأصل في «سجل الأصول».',
      );
    } else if (fa && view == 'inquiry') {
      step = bi(
        'Search by employee, location or serial number. Check the journal status. For assets awaiting posting, open Pending additions.',
        'ابحث بالموظف أو الموقع أو المسلسل وراجع حالة القيد. افتح «إضافات معلقة» للأصول التي تنتظر الترحيل.',
      );
    } else if (!fa && scope.isEmpty) {
      step = GuideTopic.banks.instructions;
    } else if (form.isEmpty &&
        ['reconcile', 'source', 'bank_setup'].contains(view)) {
      step = topic.instructions;
    }
    return guide(
      opLabel(form.isEmpty ? view : form),
      step: step,
      topic: topic,
      scope: (scope, view, form, selected?['id'], purchaseDetail),
    );
  }
}
