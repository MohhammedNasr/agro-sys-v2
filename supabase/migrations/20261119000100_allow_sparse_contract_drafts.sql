begin;

alter table public.contracts
  drop constraint contracts_client_check,
  drop constraint contracts_scope_check,
  alter column client set default '',
  alter column scope set default '',
  add constraint contracts_nondraft_details_check check (
    status = 'draft' or (
      agronova_private.trim_text(client) <> '' and agronova_private.trim_text(scope) <> ''
    )
  );

commit;
