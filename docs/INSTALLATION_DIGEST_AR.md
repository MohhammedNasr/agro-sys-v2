# تفعيل ملخص متابعات التركيبات بالبريد

يعرض AgroNova المتابعات داخل العقد فورًا. يتطلب إرسال البريد تفعيل العقد من مسؤول قاعدة البيانات، وتعيين فاطمة مشغّلة للعقد وربط حسابها بعنوان بريد مؤكد يطابق بريدها في دليل الموظفين.

## إعداد الاستضافة

1. فعّل إضافات Supabase Cron و`pg_net` وVault في المشروع المستضاف. تحقّق من أن دورَي `anon` و`authenticated` لا يملكان صلاحية قراءة `net.http_request_queue` أو `vault.decrypted_secrets`.
2. اعتمد نطاق المُرسِل في Resend. أنشئ مفتاح إرسال مقيّد للنطاق وأضفه من واجهة Vault بالاسم `agronova_installation_resend_key`.
3. من محرر SQL بصلاحية مالك القاعدة، استبدل معرّف العقد والبريد بالقيم المعتمدة ثم نفّذ الإعداد التالي. أيام الأسبوع تتبع ترقيم ISO من الإثنين (1) إلى الأحد (7). حدّد أيام عمل الموقع عند اعتمادها.

```sql
insert into agronova_private.install_digest_config
  (contract_id, sender, vault_secret_name, enabled, starts_at, workdays)
values
  ('00000000-0000-0000-0000-000000000000',
   'AgroNova <followups@example.invalid>',
   'agronova_installation_resend_key', true,
   '08:00', array[1,2,3,4,5,6,7]::smallint[])
on conflict (contract_id) do update
  set sender = excluded.sender,
      vault_secret_name = excluded.vault_secret_name,
      enabled = excluded.enabled,
      starts_at = excluded.starts_at,
      workdays = excluded.workdays;
```

إذا فُعّلت إضافة Cron بعد تطبيق الترحيل، سجّل المهمة مرة واحدة من حساب مالك القاعدة.

```sql
select cron.schedule(
  'agronova-installation-digest', '*/5 * * * *',
  'select agronova_private.install_digest_run()'
);
```

## متابعة الإرسال

يفحص الجدول المتابعات المفتوحة المستحقة أو المتأخرة كل خمس دقائق، بين وقت البداية المحدد والظهر بتوقيت القاهرة. يرسل ملخصًا واحدًا لكل مشغّل وعقد ويوم محلي عند وجود بنود. يقرأ أحدث وضع عند الإرسال الأول ويستخدم الرسالة ومعرّف الإرسال نفسيهما عند إعادة المحاولة. تلغى إعادة المحاولة إذا أصبح صندوق المتابعة خاليًا أو تغيّر عنوان المستلم. يطبق الملخص التالي أي تغييرات لاحقة في البنود.

يحتفظ `agronova_private.install_digest_deliveries` بحالة الإرسال وعدد محاولاته ومعرّف المزود. حالة `accepted` تعني قبول Resend للرسالة. لتعليق البريد غيّر `enabled` إلى `false` في إعداد العقد.

[دليل Supabase Vault](https://supabase.com/docs/guides/database/vault) · [دليل pg_net](https://supabase.com/docs/guides/database/extensions/pg_net) · [واجهة Resend لإرسال البريد](https://resend.com/docs/api-reference/emails/send-email) · [منع الإرسال المكرر في Resend](https://resend.com/docs/dashboard/emails/idempotency-keys)
