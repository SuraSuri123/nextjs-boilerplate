-- Every read the apps make works inside a read-only transaction, as
-- PostgREST runs them. A failure here stops the run with the error.
:as_owner
begin read only;
do $$ begin
  perform set_config('request.method', 'POST', true);
  perform private.check_request();
  perform my_profile();
  perform list_products();
  perform staff_list();
  perform sales_of_day(current_date);
  perform receipts_of_day(current_date);
  perform device_list();
  perform vat_report(current_date);
  perform shifts_of_day(current_date);
  perform * from income_summary(current_date - 30, current_date, 'day');
  perform list_moves(current_date - 30, current_date);
  perform product_moves(1);
  perform * from stock_report(current_date - 30, current_date);
  perform * from product_sales(current_date - 30, current_date);
  perform branch_list();
  perform price_table();
  perform branch_summary(current_date - 30, current_date);
  perform * from income_summary(current_date - 30, current_date, 'day', 0);
end $$;
commit;
select tests.ok(true, 'all reads run in a read-only transaction');
