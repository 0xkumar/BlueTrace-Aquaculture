-- BlueTrace: EXISTING PROJECT upgrade, matched to the 17 December 2026 inventory.
-- Run this complete file once in SQL Editor. Safe to run again.
-- Existing farm, pond, cycle, inventory, Auth and Storage records are preserved.
BEGIN;
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '120s';
SET LOCAL search_path = public, extensions;
SET LOCAL check_function_bodies = false;
DO $environment$ BEGIN
 IF current_setting('server_version_num')::integer < 170000 THEN
  RAISE EXCEPTION 'Use a Supabase PostgreSQL 17 project for this release';
 END IF;
 IF to_regclass('auth.users') IS NULL OR to_regclass('storage.objects') IS NULL
   OR to_regprocedure('auth.uid()') IS NULL THEN
  RAISE EXCEPTION 'Run this file in a Supabase project; managed Auth and Storage are required';
 END IF;
END $environment$;
DO $serialize$ BEGIN
 PERFORM pg_advisory_xact_lock(hashtextextended('bluetrace:database-consolidation:2026-12-18',0));
END $serialize$;

-- Check known definitions BEFORE changing anything.

DO $verify$
DECLARE expected jsonb := '{"tables":{"farms":["93b9e95135bf4538e59a21dc93091a1a"],"ponds":["28eac9c5e17194468c0014f5de444055"],"reviews":["643e6810e12f96a7c0d9c24368c71f3b"],"harvests":["a26c5c36c0bf1e2981b2c86f1e703382"],"profiles":["dfc494cbe066613107c7a80f02322af7"],"audit_logs":["b279194e7eff71d87783d7102b5f5d85"],"feed_rules":["cc7d676f2c002867e2e5a2a3b89edf84"],"pond_stars":["40f5cb108ef37dcdc2e1ab09b1555be0"],"buyer_deals":["1ab94796a2720c5daa57b18b06a886d7"],"feed_prices":["569b385a1b28969a9a7bda493f60a598"],"pond_blocks":["1cfb5c39fa3bf989c552b7c942bb7c8f"],"buyer_prices":["61fd2b145a93be0d5abc365e0d664dfe"],"farm_members":["c82f64ac74fdc526733d0a72ce504381"],"count_samples":["b2efe3bf59a3c74907d49a012b6c8a32"],"feed_products":["59184a036d8e784b21cab2dbccbe3dfb"],"notifications":["4b8afe73b9b75152b60f12b9268e0d44"],"safety_events":["0b576538eb0efff554bb5518ef081a34"],"buyer_profiles":["f00b23adbd8e2f6d02f1a07424631eff"],"expert_answers":["38d2dab017258424ad2f0d1070c7c3fd"],"harvest_awards":["a5290a71c3ac24e77fc7cea5b0c9ab28"],"community_likes":["19ae7fdbb6486634cabbb09858b989f9"],"harvest_invites":["f3d48afc2aecd63ea1f39d9d84257794"],"inventory_usage":["acf69022743936faf0f30c77270f9d13"],"manual_expenses":["e212443e6b391cc951689020db9963d5"],"seed_agreements":["55ec483f3d83de83a98de7b811f4bafe"],"community_photos":["cd3b549149897b3552d5d0acfb910fed"],"expert_questions":["4098b6a9b2b008f96fdaf1aed43872c0"],"farm_invitations":["7d47db789a5e059d23ebddce90d186c2"],"harvest_messages":["cdef324f61faa577f9ed94b1757100d1"],"pond_crop_cycles":["c2f95019b1085eadb518c057834e87ac"],"pond_tray_checks":["02d2c861712fcf703a3efbeb6eac1295"],"store_pl_records":["84832be9f065c30b5d62003dde176c6c"],"community_answers":["2d4be7321d2e6d166e7bea0fdd97acac"],"community_reports":["ddade57d6f39117ea0381b71e47f4706"],"growth_benchmarks":["47888ee52dab719078b6a78c19d15778"],"hatchery_profiles":["434cbbe38bf7a41f12b2ac0bf10df121"],"platform_settings":["2ce617ca0345fc960c1a08f4b398a247"],"pond_cycle_shares":["4b50b5f12e4a28b4d17d51703ac04a44"],"pond_feed_entries":["75a3ba98c265b10afaac1c1ddb4a7052"],"pond_preparations":["88fa2a736e31d34fce5abe216ea24499"],"shared_pond_stars":["8270472cc93745e7afc449f67836f7a0"],"inventory_products":["c7cd53bc78a72ef36c7a3515a1a8b5b5"],"inventory_receipts":["6c36aa88d91876a3a6406916999dd2bd"],"inventory_removals":["bad01738bca77ec7ff0f852bbdbd8282"],"pond_block_members":["ad9457b9ccc0da5b6d1acf418d80cb02"],"pond_water_reports":["d722fe65cc9b7e69457a19a618c64bdf","bf3e073ebde394a10574db6c2d17b5f6"],"buyer_join_requests":["cb3ce4d65490ccdd0becffe9aaf0a05b"],"community_questions":["6df9fb6fa7d89add05335534bb451be0"],"farm_record_origins":["3c636c5cbcd6c22bde6a2faa70886e25"],"farm_reset_requests":["d8540e098a428601980ebb4276314ed7"],"harvest_submissions":["0164bfcd4083702f9a14bee31f4a8001"],"pond_cycle_counters":["c40d6c83564bae7e723a185dafa22e14"],"pond_seed_stockings":["e24eacb2da00a93cbb6d70605f777654"],"pond_vibrio_reports":["28d441e7335c3b389f3a9fdf1446a4e3"],"pond_activity_events":["2fbb24b249b8dc4b9c0dbeb8fd77be72"],"pond_harvest_records":["c2d0130d97a105fd79e44d6e29889732"],"growth_benchmark_days":["33b52f179de95fdad02516b963a2832b"],"harvest_finalizations":["033e37ae465f4cce2118c1570d89792a"],"harvest_opportunities":["a67613e452ec312d65030726ff44d319"],"inventory_allocations":["5a565011de6d27825087166d2ab027ce"],"pond_feed_day_details":["fb0baf3370847acce3dcd9abf1779832"],"pond_metric_snapshots":["aed16fa04eca121c4d21f53b272f3e92"],"reference_price_lists":["6f46428506ba9f90ba6daecb87e5a634"],"seed_pond_allocations":["5e5e542a4f6a679789168345c7e5524a"],"store_activity_events":["22657f30539a05f5bb3c175a2b49821f"],"community_restrictions":["b7350b75a86fe086bf23289417d77bb7"],"hatchery_join_requests":["2ca84f8f2c8b631e64224d1006355e50"],"inventory_stock_totals":["02cbc57c623f6bd9ad530aa66cd82aff"],"pond_nursery_transfers":["e26cfdf85fece44b7f407a8a2b006e73"],"farm_feed_catalog_links":["297eba55e3a716e30d951b473b6ae23f"],"farm_member_pond_access":["ab38525779f48237003c171b722217e0"],"pond_cycle_record_links":["b0f8d1aeba512622a8ca09f52d8fb4c6"],"reference_shrimp_prices":["e77a8ab6f62519f4dd8d32a1930a4bb9"],"store_pl_cost_movements":["4856ed3bc62265dfe3d0306063ecf89a"],"farmer_report_selections":["29ce19fb2a611420d7fc52949f79cada","a422ef026f55eb9c9840d0cae3ebac2f"],"pond_application_entries":["6e8fa91a3e65ed422d329c70460be3c5","9c3f752462b66f7133eeb07802f0ec4b"],"pond_cycle_edit_requests":["740bac08233c53c9f667b0e311c9fee6"],"pond_growth_observations":["7995d8d89fa9c8a880fb5926b231314d"],"pond_share_lookup_limits":["4b84406d03d20a73fbb8cebab87deba2"],"store_lifecycle_requests":["5d626d7933fdef230f44f59112b612b5"],"store_purchase_deletions":["e0e67506016f3a5f67106428fc0c748b"],"application_catalog_items":["0fb31bcf10519f3e24729c66c8bebb8f"],"farm_reset_deletion_scope":["ee7991b2176ba6ad92fc9240ff7de655"],"store_entry_edit_requests":["4e423c2fbb110cd823248cdbc20fa5bb"],"store_pl_removal_requests":["ad3c0ecca5e0bb80afc235650d03d19d"],"hatchery_species_availability":["8fd2287ac31a3959211a21543f4f8bd3"],"inventory_removal_allocations":["cf3a9b5234b68b119cebfe7ba248e7c6"],"pond_share_successful_lookups":["988e435c46f03d4f77d006cdd275c3b0"],"pond_nursery_transfer_allocations":["44de6c508bbd94d680da810b7a704f8a"]},"functions":{"set_updated_at()":["f31948008b047f54d336ef723d348815"],"is_expert_staff()":["3a1477d605ef693cd6a39b2872f407cf"],"community_member()":["fceb8c1a0679adcab2eb3ac8cca87490"],"keep_record_pond()":["75f3ef643636611fe080d6b3bbcb5dff",null],"is_platform_admin()":["535b5310cf96dbc70878afaf7e57bd45"],"community_can_post()":["40429d2d89f7b524490103b54076c5b9"],"valid_mobile(p text)":["ff89d4da3b04ff7b693e79c378e5e432"],"audit_pond_boundary()":["ecea5a7c73fe650027c3e83112f97eea"],"current_report_farm()":["2feba8b4f21898fcb4666ad3f7d26bea"],"has_app_data_access()":["967e064c314dbd72a4c80b717c9e939a","50d5d20a7af26c2e0e0e010fdf89df64"],"can_view_marketplace()":["ab5d45cb467d9bf9605663794bcd47f5"],"handle_new_auth_user()":["e450399785a9d7397b7cbfc7e2d25329"],"bind_feed_record_crop()":["991c7bc38a46dde0618285292d8b7860"],"capture_pond_activity()":["471567424d03be05b23f6c097f0efca1","cc99acd37adbe1a6ea68a457cbcdf89e"],"capture_store_pl_cost()":["cc2c0f2c20e995c4f731b8cca1791366"],"get_pond_organization()":["7fe993b0e9e80bf9bd85dfc65c01b028"],"guard_store_lifecycle()":["de99970fc0f29471eeb9849cb67a5806"],"inherit_nursery_batch()":["09b0db642e9896b326f76418bfa0557b"],"validate_buyer_mobile()":["ef101e510a1e1da053787a1ed74213d2"],"validate_quick_record()":["1683a4d1699079cba7825a2781ba8af1"],"capture_store_activity()":["03ebb50d4bfebe560baa12f31615a65c"],"guard_daily_lab_report()":["7f37f390428c985e1cef9ab37abfbbe1"],"pond_share_active_user()":["08722414cd155f5ee736061ace256cef"],"set_cycle_registration()":["e9f9453f651d330dc1e76d4b8bcc9620"],"validate_farm_timezone()":["75034226651a44eb69ba744aad085947",null],"validate_pond_boundary()":["5df3b2000f24bd80b1aae6a0bd68672c"],"validate_vibrio_report()":["72b2a46631b7d7d16c0caf0816aef253"],"audit_pond_location_pin()":["61e4c41fb077ec9ec441c41344e5ca2d"],"prevent_second_stocking()":["78973ea4855f159f7658ad5c182d92c8"],"protect_reset_workspace()":["ef0cfb81fcd1140f2e93694744ebea08"],"snapshot_store_addition()":["331e1575eb3a74fe5064eab220e82615"],"touch_pond_location_pin()":["6eaed5934b64418d3943976dde91b4a3"],"touch_sampling_revision()":["8d093b794991553cc80899eb142816a9"],"assign_pond_cycle_number()":["056abc2e0edf9042fcffa95086646cd6"],"community_assert_posting()":["da2f520a47a6f671f3babb97d2b8de81"],"get_farm_team(p_farm uuid)":["da37c8bf4f33d96d578d1e64980460e9"],"get_farmer_report_cycles()":["d60df4173850bb3664b08e47201d9f61"],"guard_inventory_activity()":["18c088e6871b47ecf6312945b6e36e70"],"protect_store_pl_expense()":["69bcb14bab615cc3052017b80a94515c"],"remember_pl_purchase_use()":["e790a6aaf9e92fb546342ec48f40b7cf"],"can_write_pond(p_pond uuid)":["acf605f64908ffe2e43bb05033ff1b50","60c886ae3f5ae50c0f0c96a890e2b601"],"guard_harvest_observation()":["85cb85ebae111c7c9f89e414d91b2c6b"],"guard_store_pond_activity()":["def9564577831b876e4b480610ee35d6"],"inherit_nursery_crop_name()":["49e754fdfca86779b2b9e495a8578603"],"is_farm_member(p_farm uuid)":["20b7137a7139f28635bfd83c2d2156e6","1fac932bf7aaaf068d40dbbdbe419a2c"],"validate_feed_day_details()":["47a59db82fa3d0e13efab234209b02e5"],"validate_treatment_record()":["874610941c839a41efc5f7b34ae52d12"],"can_access_pond(p_pond uuid)":["486d3c98a176a3546bd0b5707e96bd9d","02de539775ba85359113edcffbffee9d"],"capture_initial_pond_stock()":["670116515d6432ac66084a5f798400c6"],"get_pond_cycles(p_pond uuid)":["906b6dceedf27401d76824d40ba037c6"],"is_approved_buyer(p_id uuid)":["ce04cd1699ce29b94971b89a9a2f490f"],"protect_inline_feed_ledger()":["3208892caca408f97bf7b087ebc116a8"],"require_store_feed_product()":["632c9d20f6f6277cbe89b8d2f0175f2a"],"track_reference_price_list()":["d4dde35eb62693d8ece898799d8e0dc2"],"validate_count_sample_date()":["77673f36a4eb25b21738c6ccaf243d3e"],"clear_deleted_farm_metadata()":["98675a342b3d718f578e0c16878a85c7"],"get_store_access(p_farm uuid)":["fc991e2f185768baa28116acb97d019f"],"guard_reset_workspace_write()":["668fc5839624747759141222bf4f2be2","1378c28cbb4a34819750c29ed24ab7a0"],"remember_farm_record_origin()":["2c0873702fa101fe8d16a5e2120c53ae"],"audit_pond_boundary_location()":["5b5a99e6c8cf708ba2e2a0eef518306a"],"community_lock_replied_posts()":["3137c6cae225be3865e30e2805c63867"],"current_pond_crop(p_pond uuid)":["a9b8f3ff46cc40011a7e2b36f7028cee"],"validate_daily_other_expense()":["fbf44261e95ab8c6e3a9c6f857809a7a"],"attach_store_pl_stocking_cost()":["e7cbe9a4f185d6663c7e806c6be6afbd"],"bind_pond_preparation_to_crop()":["e58639238016c36324b551cf45c603dc"],"capture_store_product_details()":["18a1501d94c863cc2fd5cdf7410a84ab"],"farm_reset_record_farm(r jsonb)":["b794fa189d9582c42dcfa0c39be270db"],"invalidate_sampling_estimates()":["025e5d62da78563171881a788be062a2"],"preview_farm_reset(p_farm uuid)":["dadbdb2d864e1fa3ec6c6c3e30d7a075"],"track_store_product_selection()":["32648af5731a0269b9e383aaa790c83d"],"validate_farm_pond_assignment()":["33b0b41aec780258b265cc289f1d60ee",null],"can_add_store_stock(p_farm uuid)":["99ffbdbf1ba578c50173b76a9a51e268"],"capture_pond_cycle_record_link()":["de8e1bfa3902e2131696e8713b17d618"],"capture_store_activity_details()":["fe208ea2a71366a971fd44161f13aaaf"],"capture_store_product_activity()":["79cff637b2942a76f0d4c04579b4259a"],"close_pond_cycle(p_pond_id uuid)":["a4c1f1f396adcafd95d7988d57b3e3c8","9ba6af68ed452befc57cdc73a781e571"],"enforce_nursery_effective_date()":["5487c1afd22ad38bd52c5e78a8eea266"],"farm_reset_deleting(p_row jsonb)":["b7bc1238c102b019e38d7583b123f495"],"get_inventory_stock(p_farm uuid)":["51ca75f4786f532f36fe398170f106ae"],"get_pond_financials(p_pond uuid)":["118439b7fc563a6a6ff0650b83794937"],"get_pond_preparation_summaries()":["e1a5a22998d33244183935a8cfa73795"],"guard_store_product_definition()":["84783baa0f9259d89ef10caabee66852"],"normalize_store_variant_insert()":["0dec4204fe30ff59c7faaa34fe580883"],"owns_inventory_farm(p_farm uuid)":["1d2651ebe2a5336a12b9463cae8f8fc9"],"prevent_store_pl_record_change()":["714450b50ae08a97d194f7eb12322eef"],"require_stocked_pond_operation()":["a27f3beb2e36fae5e7ebd64556acc34d"],"get_store_pl_balance(p_farm uuid)":["ad6bc745f9e89fd095969cd8576b22cf"],"guard_store_purchase_usage_date()":["e94d177cd716a98a0d8db8c3a65c9031",null],"prevent_duplicate_pond_identity()":["3c639f01590849f9378f7728386606b1",null],"remember_inventory_purchase_use()":["5d01ed8314857671e065497a8681b27d"],"require_store_treatment_product()":["126bf0818c2eb08124bd5535673176a7"],"start_quick_cycle(p_pond_id uuid)":["d6cf2faae52028a43f87d14932e54fef","bac408c4b0f925e92fd83f4947695e0b"],"validate_pond_boundary_location()":["8564fb763de3694fbfb2b101c678474f"],"bind_initial_pond_cycle_expenses()":["05c161954d7d26d5e42f9d7f29df0b1b"],"farm_reset_pond_setup(p_farm uuid)":["66c26b68b7e32473d797ae976bd63ef7"],"get_pond_edit_context(p_pond uuid)":["c1a406127ea0e4729e0c86a9c77bf279"],"get_running_farm_overview_inputs()":["29e2226c19b5b9b66af5e504bdc397b1"],"get_shared_pond_cycle(p_code text)":["96f1bd9452004b485e3c8c57c61c1a77"],"get_store_batch_usage(p_farm uuid)":["b1d5bf5f00efac5623db2f315a018b02"],"get_store_crop_report(p_crop uuid)":["6a3679c2d2325f0fbe839f3271d8dfa9"],"reconcile_nursery_expense_change()":["e9da93ee4d249ba888423a0878af4ff3"],"reset_store_total_after_purchase()":["b8745a3306080785b22dc1ea995f4c89"],"revoke_closed_pond_cycle_sharing()":["5fd88fc542c1cf6026fa7027e810a47c"],"set_pond_application_recorded_at()":["fd61beb90abf11544ff5d339cb35d8db",null],"validate_water_report_parameters()":["2105584a4719917a825c305095754a44"],"get_farm_report_cycles(p_farm uuid)":["16890c9014f288dffb3067d62f442223"],"get_pond_cycle_sharing(p_pond uuid)":["f594c528934b8224957130a9a9db5f2a"],"protect_pond_cycle_history_record()":["521504980bc76eed1d671c2f3869dd3d"],"refresh_biomass_after_feed_change()":["3ed85b4971e314d949cc1bbb7fbf1044"],"store_product_name_key(p_name text)":["2dc74fd20dd065b2a1df60a437e22091"],"store_product_selectable(p_id uuid)":["7b1ecd58f5155b1939ae9ac80735825f"],"validate_feeding_tray_observation()":["4ff70d91a3b8ac2eea88f932cf8c105f"],"withdraw_buyer_deal(p_deal_id uuid)":["05613122265020fe00ded4082fb30871"],"capture_store_activity_edit_values()":["5a5c6cfe23b96d0ecb9eadd2edfe6274"],"community_photo_visible(p_path text)":["92e0a15a0bbce3e20d4934af26b780e6"],"get_other_expense_input(p_pond uuid)":["633a20e3b9fb08028e527c04b0a36e8c"],"get_starred_shared_pond(p_code text)":["cf26682ad80205a2c1ac8df0ed2649eb"],"prevent_duplicate_active_pond_name()":["e77663423d30a91c819540401af19bb4"],"refresh_biomass_after_count_change()":["3ed85b4971e314d949cc1bbb7fbf1044"],"reprice_store_pl_ledger(p_farm uuid)":["c1ab42f5efed19fa2966c6edcf1e96a5"],"can_view_pond_financials(p_pond uuid)":["3a103a3de4aaf5cd3e115287127fc89c","be4abd3afcb810c8cbdb0f314da417a1"],"cancel_harvest_opportunity(p_id uuid)":["c0e95e8112b2d70f926723b6dee8be04"],"get_farm_overview_inputs(p_farm uuid)":["0a3c7df7f2eae78a94bf664b4959f029"],"get_inventory_crop_usage(p_crop uuid)":["976342857bf1db598fc019115f583d12"],"get_inventory_pond_usage(p_farm uuid)":["966ded19366b8d1e81a02046f48cde18"],"pond_preparation_summary(p_pond uuid)":["aad8b403d2d269c08712898bb5bdf038"],"prevent_deleted_pond_record_restore()":["05a853cfa8f2cab3a2d90e667038dfa9"],"recalculate_pond_metrics(p_pond uuid)":["79c9dce50c86f051333c4e577394332a",null],"reconcile_nursery_feed_entry_change()":["e2c65d2ff81a5ddb2d5be799ed36175b"],"search_shared_pond_cycle(p_code text)":["1c896c65ddf7bc8050d3553ac27190be"],"set_pond_preparation_record_context()":["09c5bab02d347d866ad05d2564e4c4e6"],"store_cycle_is_protected(p_crop uuid)":["09524f81a514d864ecd49c0700736b31"],"forget_unused_store_product(p_id uuid)":["9ef05dd8841ec5aaca5a9d96b01e56e5"],"get_live_pond_stock_value(p_pond uuid)":["c6944ff77812d1a8d96f2b40b5fed435"],"get_pond_cycle_financials(p_pond uuid)":["702b875c2f3c1d45ae72dc76ef860907"],"prevent_deleted_store_purchase_reuse()":["e7c49759fbedcec1c588f45748385277"],"reconcile_nursery_store_entry_change()":["5a9e6d5b8ac8178660103640a93e5f78"],"restore_inventory_product_with_stock()":["4add1fb145e3331c6b74fb9084a5b8c5"],"shared_pond_cycle_summary(p_code text)":["0e37a57467be2ed0a71ca6dd74ee703e"],"can_read_farm_feed_product(p_feed uuid)":["9f8a946402584335d0b2cb6ed81f95ae"],"community_photo_unattached(p_path text)":["96abe3cb12219f4e4daf8d8b8aa9fe9a"],"consume_pond_share_lookup(p_scope text)":["23ff46ec52d2b7f0243d561b6c86a39e"],"get_farm_pond_organization(p_farm uuid)":["3c29da9056f4ed6d392acb73f5d59a5a"],"move_preparation_for_nursery_stocking()":["bb37e497f5dbed0638620cffe69976a2"],"set_initial_user_type(p_type user_type)":["0bc7dd56df33527c24ddbcb06c96ca3a"],"canonical_store_feed_brand(p_brand text)":["dadd2cec5af651b37f3e8de2c4260c68"],"confirm_harvest_offer(p_message_id uuid)":["d2208af9116143f9c9c962b2ab199640"],"get_pond_insight_financials(p_pond uuid)":["b5c1ce44b861ee50e4ceddcd6d6214cf"],"calculate_pond_boundary(p_boundary jsonb)":["fd94a700731c4c3ab598eb22e56345c7"],"claim_farm_invitation(p_invite_code text)":["42f17dadaf06c9f2e1ca69fc767f8f9f","592e4e2098998d1660c56369b9b49c1f"],"community_review_report(p_report_id uuid)":["26c327b912a0bf812f905d70cdd6444d"],"get_pond_crop_feed_breakdown(p_pond uuid)":["070aaa0836ab8e06b008e997ac84949b"],"get_pond_operational_metrics(p_pond uuid)":["615022690e8a1e7c17ef1b4e8d2d84fd"],"get_pond_preparation_history(p_pond uuid)":["341d50205041d266ab118b8afaa2422a"],"normalize_store_product_name(p_name text)":["a5b855ed0cb9d39bc0452436db3d7cf8"],"pond_stock_valuation_details(p_pond uuid)":["58bef0be00d42e838769868775aee72f"],"refresh_feed_derived_biomass(p_pond uuid)":["efffd4d65674d01af8568c544abe905c"],"reprice_inventory_receipt(p_receipt uuid)":["77d8763d369a0318f0721496960f1f2b"],"pond_cycle_history_feed_total(p_crop uuid)":["b263db4a13d1ac787c8fe379b3725b80"],"prevent_deleted_tray_observation_restore()":["d30a23e92111869b509c96c1842bc7a0"],"reconcile_nursery_store_costs(p_crop uuid)":["518271482671008fcde0de499dcd25ea"],"store_activity_value(source text, r jsonb)":["e2f79fda78c1a62d567774bbbaa05b44"],"store_receipt_is_protected(p_receipt uuid)":["0a33767c807a645a9b5f0640fb012aa2"],"confirm_seed_agreement(p_agreement_id uuid)":["a19a566f12207d7a7d13307bbc92926c"],"pond_activity_value(p_source text, r jsonb)":["47eb91d68cfaee4532dcb5eb18956e6b"],"store_receipt_purchase_date(p_receipt uuid)":["cead05b756fab852563127857ce1f44f",null],"pond_insights_feed_percent(p_weight numeric)":["02099557d7524abe709eef953fd6dc8d"],"pond_insights_selected_snapshot(p_pond uuid)":["35dda040d3d477cdc1e15384a2042ed1"],"get_store_pl_available_purchases(p_farm uuid)":["c0fead6eb2f9cf80fa1655c2c0be7e4e"],"pond_insights_stock(p_pond uuid, p_asof date)":["b7b22b3bacf4f260caba036fced83dd7"],"accept_harvest_finalization(p_harvest_id uuid)":["2d1644293866ed2a4c7a5cd2ddbd9bc9"],"store_pl_purchase_is_protected(p_receipt uuid)":["a88978d7ff5a1b3b750df1f89b094d47"],"farm_reset_json_references(r jsonb, ids uuid[])":["c417a6347457c7a45f9abeb1ab142312"],"pond_share_fields(p_row jsonb, p_fields text[])":["d80cb2285cf9e28c6f3f16da0164dc22"],"crop_feed_breakdown(p_crop uuid, p_through date)":["40d2c0eef440d8ff165464dc2246420c"],"get_pond_cycle_history(p_pond uuid, p_crop uuid)":["33b84f9ab0c245f8e593c794b6665d05"],"nursery_crop_totals(p_crop uuid, p_through date)":["a4b59a26b5c684437dc7a83d4f90cedf"],"pond_cycle_inherited_unpriced_costs(p_crop uuid)":["ea835c458cbb356cbbd2ad4506d698ab"],"redate_inventory_usage(p_usage uuid, p_day date)":["5d787ba7858ff2629ca9657a476aebc2",null],"create_pond_block(p_name text, p_pond_ids uuid[])":["a27ee3897b69a42d112958d89aa414cd"],"ensure_pond_preparation(p_pond uuid, p_crop uuid)":["a62a8bab1e1abe302d33dd18a1a3a795"],"capture_store_activity_row(p_source text, r jsonb)":["a92a06229fcdc53b3a02d55d4391d0d2"],"reconcile_nursery_crop(p_crop uuid, p_seen uuid[])":["a4e3382e62607a9569e80ea8a08d7ceb"],"start_harvest(p_deal_id uuid, p_harvest_date date)":["7ed61b3dd2736fa008c6f84f525853d1"],"remove_farm_team_member(p_farm uuid, p_member uuid)":["1fd4620b530d85f8e69a106897554485"],"save_harvest_observation(p_pond uuid, p_entry jsonb)":["3079b39a15feef7334bacc2ad526c842"],"store_activity_is_protected(p_crop uuid, p_day date)":["8bc89eaf2d7d96e8d308f9116f467f9a"],"pond_insights_total_feed(p_pond uuid, p_through date)":["7e33283ef91c760f2ddb7b30aac68ff9"],"pond_preparation_first_date(p_pond uuid, p_crop uuid)":["ae8c53db2b7b4a107c4cd21f6a46564f"],"save_store_activity_details(k text, b jsonb, a jsonb)":["22e3ad350cfed6df684039bb2e41d0c1"],"delete_farmer_report_selection(p_farm uuid, p_id uuid)":["177bd4a6290e2357df471a987f627878"],"pond_insights_weight(p_density numeric, p_doc integer)":["3685f47814d3db8419e36702bfbbba54"],"set_pond_cycle_sharing(p_pond uuid, p_visibility text)":["38b5bb5394e4b57b84e283d92e371d44"],"community_set_like(p_question_id uuid, p_liked boolean)":["31ce10fd01104a92a7fca45271e0b3aa"],"respond_to_buyer_deal(p_deal_id uuid, p_accept boolean)":["c161e7dd56483767482549b0e648c734"],"resize_inventory_usage(p_usage uuid, p_quantity numeric)":["d8c7c85349a36320fdea5b3e0296d9e5","8cb42c566c4408f0c1ce27aa5590d7d8"],"set_technician_access(p_user_id uuid, p_enabled boolean)":["2239ca3c6f1f272851891e8ae3c1cb6f"],"moderate_review(p_review_id uuid, p_status review_status)":["81e0c170247fe23145f2ae2514486b4e"],"save_feeding_tray_observation(p_pond uuid, p_entry jsonb)":["7a3fc1125bf13b3838ba9a786bd3501e"],"pond_cycle_feed_display_name(p_feed uuid, p_inventory uuid)":["95336bb383b4e318843a655b882b1e14"],"get_store_purchase_dependencies(p_farm uuid, p_receipt uuid)":["7840abfc59f549dfe70e06a608e0c6a6"],"save_feeding_tray_observations(p_pond uuid, p_entries jsonb)":["f011a91537155496dfe9338d3f3a3214"],"store_category_only_change(before_row jsonb, after_row jsonb)":["9653618c8cd549bbc52dce6294b01f4a"],"nursery_allocation_quote(p_crop uuid, p_day date, p_pl bigint)":["8e840458195ce88f63c4296bae3ff2dc"],"pond_cycle_application_category(p_inventory uuid, p_pond uuid)":["bdab51a2927705d5bfe0fb0f25a12793"],"reconcile_store_costs_after_reprice(p_crop uuid, p_seen uuid[])":["f1707f8c08d10c9ebedd83b0d42b1921"],"update_pond_block(p_block uuid, p_name text, p_pond_ids uuid[])":["2a29160960aa2547f8722513f49b9e02"],"reset_farm_data(p_request uuid, p_farm uuid, p_confirmation text)":["73a6435e85a0c1f15e95347076c5b5de","c82a1e5be53009a25a7388e0934446e6"],"set_platform_application_active(p_item_id uuid, p_active boolean)":["ad7958d084f9999370a7adffbfa11ad2"],"create_farm_pond_block(p_farm uuid, p_name text, p_pond_ids uuid[])":["343ea988d78e09fb5620846097b0bca1"],"create_farm_workspace(p_name text, p_location text, p_request uuid)":["d5e20ca67d81426c89841394ce3bbb33"],"reconcile_nursery_feed_after_edit(p_pond_id uuid, p_feed_date date)":["414c0b6e73b62673444d5a38969b4277"],"send_harvest_message(p_invite_id uuid, p_body text, p_price numeric)":["a212528936d23569ec6ea3a1d78b101d"],"set_pond_starred(p_pond uuid, p_shared_code text, p_starred boolean)":["afbb204d0d4a76628314f7dbad82f5c6"],"resolve_store_edit_product(p_farm uuid, p_product jsonb, p_unit text)":["a657c18d5f314a56c6aca7647f78034f"],"community_block_user(p_user_id uuid, p_blocked boolean, p_reason text)":["2def2d57853936c23ef073a2ef3d884d"],"get_store_edit_history(p_farm uuid, p_offset integer, p_limit integer)":["6293ac07a80efa47302b8279c5d0a73c"],"save_pond_record_entries(p_pond uuid, p_feed boolean, p_entries jsonb)":["6ec93c870de78fbf7eca09c916223004"],"delete_feed(p_pond_id uuid, p_feed_date date, p_session_number integer)":["7a675ce6a40693b99e3b5ad34ed9b5cc"],"get_store_stock_history(p_farm uuid, p_offset integer, p_limit integer)":["a6035a4daebb63f7e75d480f6104342b"],"get_farm_reset_cleanup(p_request uuid, p_farm uuid, p_confirmation text)":["e4a5a3e6bc354c9ea92fbd9e73e0e640"],"update_daily_report_observation(p_kind text, p_pond uuid, p_entry jsonb)":["894e3e4b0b2f9bffed85795d504537c2"],"reset_farm_data_cleanly(p_request uuid, p_farm uuid, p_confirmation text)":["61a59161ed085bacc6a650f691978977"],"set_store_variant_retired(p_farm uuid, p_product uuid, p_retired boolean)":["73a7681967a37e29767f4b3e26059005"],"community_remove_post(p_question_id uuid, p_answer_id uuid, p_reason text)":["264a168f110271119f4a3b746de6d253"],"get_store_monthly_consumption(p_farm_id uuid, p_month date, p_pond_id uuid)":["b58126323cf554aff7891e746c2f8c84"],"respond_seed_purchase(p_agreement_id uuid, p_accept boolean, p_reason text)":["3dfba34aa902f56fad927f667ae3d103"],"capture_store_activity_details_row(source text, r jsonb, historical boolean)":["7590a98460614b28f991c5251c067f19"],"reset_farm_data_completely(p_request uuid, p_farm uuid, p_confirmation text)":["6a2a88300cd8456e49c438bef55c1f80"],"resolve_store_category_product(p_farm uuid, p_product uuid, p_category text)":["4896c4d45d6782af22cbd1850a3f4e1f"],"allocate_seed_to_pond(p_agreement_id uuid, p_pond_id uuid, p_quantity bigint)":["a542a711363b40ef03feed5609193ab8"],"generate_farmer_cycle_report(p_farm uuid, p_cycle_ids uuid[], p_saved_id uuid)":["cec6b2bd94182f3c91d51aab17c2859c"],"set_inventory_product_archived(p_farm uuid, p_product uuid, p_archived boolean)":["7d55cc31f6c44232847cca0079b317af"],"save_other_expense_inputs(p_pond uuid, p_crop uuid, p_date date, p_entries jsonb)":["1c0f0d99280bde5d9d3cdd7447cbc1e6"],"review_buyer_join_request(p_request_id uuid, p_approve boolean, p_review_note text)":["48673db47f3c5e89aa86a52e6019f4d3"],"store_edit_history_before_lifecycle(p_farm uuid, p_offset integer, p_limit integer)":["875a8257967446c8fee182fb8c53f8c5"],"community_report(p_question_id uuid, p_answer_id uuid, p_reason text, p_details text)":["fcce0f6686f896dadebbf47a33195935"],"save_farmer_report_selection(p_farm uuid, p_name text, p_cycle_ids uuid[], p_id uuid)":["e6f62a55fec60a37daa37b11c412698c"],"review_hatchery_join_request(p_request_id uuid, p_approve boolean, p_review_note text)":["63ff329e0e6d4cda2b0bb6f6a5a6ccb0"],"get_store_edit_history_before_categories(p_farm uuid, p_offset integer, p_limit integer)":["de5c985214d2585e8ea2a07b7b198c76"],"pond_preparation_record_allowed(p_pond uuid, p_preparation uuid, p_crop uuid, p_date date)":["03829403d9a99a48eaa0d508c308d629"],"community_delete_own_post(p_question_id uuid, p_answer_id uuid, p_expected_revision integer)":["b08cf1706f8b7ccce2d9b01b2d085892"],"delete_store_removal(p_request uuid, p_farm uuid, p_removal uuid, p_expected_revision bigint)":["7a052a631f9d6283d6ffa56f68f236a4"],"community_add_answer(p_question_id uuid, p_body text, p_request_key uuid, p_parent_answer_id uuid)":["748555dd312e24931819e87da8e020fb"],"correct_pond_stocking(p_stocking_id uuid, p_purchased bigint, p_bonus bigint, p_stocking_date date)":["731f3924737ddef5ca19aa27d2374911"],"delete_harvest_observation(p_pond uuid, p_entry uuid, p_expected_revision timestamp with time zone)":["ff83f52e0e3b36c741048acb28eee92c"],"delete_sampling_observation(p_pond uuid, p_entry uuid, p_expected_revision timestamp with time zone)":["c9537d38960148b46bd734d35159efb8"],"remove_inventory_stock(p_request uuid, p_farm uuid, p_product uuid, p_quantity numeric, p_unit text)":["637d4caf62dde1177307f5f6e2140b9f"],"save_current_reference_price_batch(p_species species, p_market text, p_expected jsonb, p_rows jsonb)":["2de846ff4c7ad49e42205d7e9cfedaf8"],"save_inventory_treatment(p_request uuid, p_pond uuid, p_date date, p_product uuid, p_quantity numeric)":["e2d099b734ed0e31bc2e8b72354067eb"],"community_create_question(p_title text, p_body text, p_topic text, p_request_key uuid, p_photos text[])":["7014843cf6cec4d4bea1ad625df91d6b"],"delete_other_expense_input(p_pond uuid, p_crop uuid, p_entry uuid, p_revision timestamp with time zone)":["cbfe89d9e453b14373eb2f238728b976"],"community_feed(p_search text, p_topic text, p_filter text, p_offset integer, p_limit integer, p_id uuid)":["43c6606e2e99752fd329ddf1e3ce8683"],"delete_feeding_tray_observation(p_pond uuid, p_entry uuid, p_expected_revision timestamp with time zone)":["98684fd0ee6f7cc946096032fdc714e5"],"get_pond_activity(p_farm uuid, p_before_at timestamp with time zone, p_before_key text, p_limit integer)":["0d25ec61e5785785e56a456a961d020a"],"delete_store_purchase(p_request uuid, p_farm uuid, p_entry uuid, p_kind text, p_expected_revision bigint)":["e2c1c794374f48aa1a5f7e07a76b9b55"],"get_store_activity(p_farm uuid, p_before_at timestamp with time zone, p_before_key text, p_limit integer)":["f4d6788187f9e5ec15d7e9e0a396eac8"],"save_reference_price_batch(p_species species, p_date date, p_market text, p_expected jsonb, p_rows jsonb)":["625af5fc2b8565c61be7edba654f3445"],"create_pond_with_location(p_pond jsonb, p_total_pl_price numeric, p_transportation_other_expenses numeric)":["20053ea86fca6ed309c1d795dbcd4c20"],"update_platform_settings(p_max_count_age_days integer, p_feed_average_days integer, p_feature_flags jsonb)":["1ee63c062cc9eadaa0f90160d7dd2181"],"submit_harvest(p_harvest_id uuid, p_count numeric, p_weight_kg numeric, p_price_per_kg numeric, p_notes text)":["3a64dd0b14ebf9ca44daccddc398619a"],"create_pond_with_initial_costs(p_pond jsonb, p_total_pl_price numeric, p_transportation_other_expenses numeric)":["3575d85050ad486da866ae012a7c32a8"],"create_pond_with_location_text(p_pond jsonb, p_total_pl_price numeric, p_transportation_other_expenses numeric)":["8455ca4f006222abe54875b8d1a1d996"],"start_quick_cycle_with_costs(p_pond_id uuid, p_total_pl_price numeric, p_transportation_other_expenses numeric)":["414df843e3c335b72442a5c02b669f77"],"preview_nursery_shift(p_source_pond_id uuid, p_destination_pond_id uuid, p_shifted_pl bigint, p_shift_date date)":["84889285414ecb0772813675707dd0db"],"delete_pond_record_entry(p_pond uuid, p_feed boolean, p_entry uuid, p_expected_revision timestamp with time zone)":["6b9dd13720b112b2e72652b8228c9d39"],"record_daily_feed(p_pond_id uuid, p_feed_date date, p_feed_product_id uuid, p_sessions numeric[], p_total numeric)":["92ba869a6fe582ed3b76e132999b00db"],"create_pond_with_boundary_location(p_pond jsonb, p_total_pl_price numeric, p_transportation_other_expenses numeric)":["0e53b0c65fa51016d861187bb4222a9d"],"save_farmer_report_selection_with_filters(p_farm uuid, p_name text, p_cycle_ids uuid[], p_filters jsonb, p_id uuid)":["6c5be4949a11b728ea0e38f6a36f10a5",null],"visible_pond_activity_value(v jsonb, prices boolean, see_source boolean, see_destination boolean, destination text)":["34756274028eeab1d79a0cfb06971490"],"append_store_activity(p_key text, p_farm uuid, p_type text, p_at timestamp with time zone, p_actor uuid, p_name text)":["f08a3fb4f5ca5fa8fb7f018c3842b1b0"],"delete_daily_report_observation(p_pond uuid, p_kind text, p_entry uuid, p_expected_revision timestamp with time zone)":["31abdcc796a74921155ad053f67c91ae"],"set_store_purchase_blocked(p_request uuid, p_farm uuid, p_receipt uuid, p_blocked boolean, p_expected_revision bigint)":["8b675a388a7798e5d1716d7c0af7cb58"],"resolve_legacy_pond_record_crop(p_pond uuid, p_day date, p_created timestamp with time zone, p_initial_expense boolean)":["11bc0b9288470db1923b10112b388b1b"],"publish_harvest_opportunity(p_pond_id uuid, p_count numeric, p_biomass numeric, p_date date, p_details text, p_buyers uuid[])":["f3b3a03003c3c511725c97b607d12110"],"remove_inventory_stock_dated(p_request uuid, p_farm uuid, p_product uuid, p_quantity numeric, p_unit text, p_record_date date)":["5dae674efc6b5e8227a890067e46b934"],"community_edit_post(p_question_id uuid, p_answer_id uuid, p_body text, p_expected_revision integer, p_title text, p_topic text)":["9ae3b6d662fcc1491d375a1caa81f1d7"],"remove_store_pl_record(p_request uuid, p_farm uuid, p_date date, p_quantity bigint, p_each_price numeric, p_total_price numeric)":["8d13702552307b24f9b242cff4795392"],"save_safety_event(p_id uuid, p_title text, p_summary text, p_dos text[], p_donts text[], p_published boolean, p_sort_order integer)":["5ad8a8d498afcc41781d6baa77c53893"],"shift_store_stock_snapshots(p_product uuid, p_at timestamp with time zone, p_sequence bigint, p_delta numeric, p_including boolean)":["fbe32e42d17e3d0353356641cd310a7e"],"edit_pond_details(p_pond_id uuid, p_name text, p_area numeric, p_area_unit text, p_depth numeric, p_depth_unit text, p_location_text text)":["7ac9324f2a01b35121f932771f571f96"],"save_sampling_observation(p_pond uuid, p_entry uuid, p_date date, p_count numeric, p_notes text, p_expected_revision timestamp with time zone)":["f7057a7c28568b8b6e5056c685cf4efa"],"shift_nursery_crop(p_request_id uuid, p_source_pond_id uuid, p_destination_pond_id uuid, p_new_pond jsonb, p_shifted_pl bigint, p_shift_date date)":["2c2d28192bbe4bf4e6670c7e8ac6a9c2"],"create_buyer_deal(p_pond_id uuid, p_buyer_id uuid, p_expected_count numeric, p_indicative_price numeric, p_payment_type payment_type, p_notes text)":["3ee28228ac2dcff393d97349e6dc19d3"],"edit_inventory_removal(p_request uuid, p_farm uuid, p_removal uuid, p_quantity numeric, p_unit text, p_record_date date, p_expected_revision bigint)":["4fa02843241af5634a6338d0ea18b5bd"],"record_feed(p_pond_id uuid, p_feed_date date, p_session_number integer, p_feed_product_id uuid, p_quantity_kg numeric, p_session_label text, p_idempotency_key uuid)":["925d2ea52127a3bcb38b88a478e6ad30"],"save_named_feed_record(p_pond_id uuid, p_feed_date date, p_feed_name text, p_sessions numeric[], p_total numeric, p_feeding_time time without time zone, p_notes text)":["065c66cb5d26395d6363b58f710511e8"],"record_pond_stocking(p_pond_id uuid, p_agreement_id uuid, p_supplier text, p_species species, p_purchased bigint, p_bonus bigint, p_stocking_date date, p_request_key uuid)":["57283e1c650455d71c3024dc22da78ff","d4b710800a6ad473e2699c6bc1690c4d"],"create_farm_invitation(p_farm_id uuid, p_mobile text, p_role member_role, p_pond_ids uuid[], p_permission_level text, p_can_view_financials boolean, p_can_view_market boolean)":["071aaad5fcb1ea63b9a4a45fa3bf9d1b"],"edit_pond_details_with_boundary_location(p_pond_id uuid, p_name text, p_area numeric, p_area_unit text, p_depth numeric, p_depth_unit text, p_location_text text, p_map_boundary jsonb)":["d204f57906a72cc81e2fc753e62a660c"],"save_store_pl_record(p_request uuid, p_farm uuid, p_date date, p_removing boolean, p_purchased bigint, p_bonus bigint, p_each_price numeric, p_total_price numeric, p_transport numeric)":["4f83cfcd7df6a649a22d1a0170138210"],"edit_inventory_purchase(p_request uuid, p_farm uuid, p_receipt uuid, p_quantity numeric, p_unit text, p_total_cost numeric, p_record_date date, p_expected_revision bigint, p_product jsonb)":["99063bf75cc534b8b43a85ce4aef8914"],"submit_review(p_subject_type review_subject_type, p_subject_id uuid, p_source_transaction_type text, p_source_transaction_id uuid, p_rating integer, p_review_text text, p_dimensions jsonb)":["e7315bcc9732ac67f9a98d2d5f90e534"],"save_daily_feed_record(p_pond_id uuid, p_feed_date date, p_feed_product_id uuid, p_sessions numeric[], p_total numeric, p_feeding_time time without time zone, p_fasting boolean, p_notes text)":["8be879da16f05ef7915a4b52a9b2300b"],"create_pond_cycle(p_pond_id uuid, p_request_id uuid, p_total_seed bigint, p_stocking_date date, p_batch_month date, p_check_trays integer, p_hatchery text, p_species species, p_previous_feed_kg numeric)":["21835462f24ea19c120a299d04abda9e"],"save_inventory_feed_record(p_pond_id uuid, p_feed_date date, p_feed_product_id uuid, p_sessions numeric[], p_total numeric, p_feeding_time time without time zone, p_notes text, p_inventory_product uuid)":["4e304cd51cdcf822277a74de56a469d1"],"edit_store_pl_record(p_request uuid, p_farm uuid, p_record uuid, p_date date, p_purchased bigint, p_bonus bigint, p_each_price numeric, p_total_price numeric, p_transport numeric, p_expected_revision bigint)":["34adbdf4ad5f00a35245b9ef8076e2ea"],"save_manual_feed_record(p_pond_id uuid, p_feed_date date, p_brand text, p_feed_size integer, p_price_per_kg numeric, p_sessions numeric[], p_total numeric, p_feeding_time time without time zone, p_notes text)":["0ee1dceaef23f7e483e3b426655fbee0"],"request_seed_purchase(p_farm_id uuid, p_hatchery_id uuid, p_species species, p_purchased bigint, p_bonus bigint, p_unit_price numeric, p_pricing_unit text, p_purchase_date date, p_batch text, p_request_key uuid)":["554224da858156367c7b35e29b67bff5"],"add_inventory_purchase(p_request uuid, p_farm uuid, p_category text, p_name text, p_brand text, p_feed_number integer, p_quantity numeric, p_unit text, p_package_weight numeric, p_package_unit text, p_price numeric)":["a5b3a715ae7b4da1280c52a413cf1815"],"save_daily_feed_record(p_pond_id uuid, p_feed_product_id uuid, p_sessions numeric[], p_total numeric, p_feeding_time time without time zone, p_fasting boolean, p_notes text, p_feeding_date date, \"P_feeding_date\" date)":["a246d835929dde2e79529cdd7ddecd76"],"submit_buyer_join_request(p_buyer_name text, p_contact_person text, p_mobile text, p_location text, p_full_address text, p_registration_number text, p_supports_vannamei boolean, p_supports_tiger boolean, p_notes text)":["6fe257e2eb6adaf832c65ae1a8ffa66c"],"edit_pond_details_with_location(p_pond_id uuid, p_name text, p_area numeric, p_area_unit text, p_depth numeric, p_depth_unit text, p_location_text text, p_pin_latitude double precision, p_pin_longitude double precision)":["32eae5bdb1f17b82b1edc8ce0691579c"],"start_pond_cycle(p_pond_id uuid, p_request_id uuid, p_total_seed bigint, p_stocking_date date, p_batch_month date, p_check_trays integer, p_hatchery text, p_species species, p_previous_feed_kg numeric, p_from_store boolean)":["18e91dea3f6cbb26141a5f1d30e26198"],"submit_hatchery_join_request(p_hatchery_name text, p_contact_person text, p_mobile text, p_location text, p_full_address text, p_registration_number text, p_supports_vannamei boolean, p_supports_tiger boolean, p_notes text)":["2e3590e52bf48ad5504c98e6b4de0179"],"edit_running_pond_cycle(p_pond_id uuid, p_crop_id uuid, p_request_id uuid, p_total_seed bigint, p_stocking_date date, p_batch_month date, p_check_trays integer, p_hatchery text, p_species species, p_previous_feed_kg numeric)":["66cccb22c0040c1f035dc3cf884c6227"],"shift_nursery_crop_with_measurements(p_request_id uuid, p_source_pond_id uuid, p_destination_pond_id uuid, p_shifted_pl bigint, p_shift_date date, p_shifted_weight_kg numeric, p_shrimp_size_value numeric, p_shrimp_size_unit text)":["316272f4bad4df88f68de7384f112e88"],"start_pond_crop(p_pond_id uuid, p_request_id uuid, p_total_seed bigint, p_stocking_date date, p_batch_month date, p_check_trays integer, p_hatchery text, p_species species, p_previous_feed_kg numeric, p_from_store boolean, p_crop_name text)":["057c3f595893800521b9a6e54b694928"],"add_store_purchase(p_request uuid, p_farm uuid, p_category text, p_name text, p_brand text, p_feed_number integer, p_quantity numeric, p_unit text, p_package_weight numeric, p_package_unit text, p_price numeric, p_feed_code text, p_record_date date)":["94452246bf7c1a303867f48f5191a783"],"create_seed_agreement(p_hatchery_id uuid, p_species species, p_purchase_date date, p_purchased_seed bigint, p_bonus_seed bigint, p_price_per_seed numeric, p_pricing_unit text, p_total_packets integer, p_seed_per_packet bigint, p_batch_lot text, p_notes text)":["4cf5281ee43c84fcf60e37683ff9d7c2"],"add_store_purchase_with_notice(p_request uuid, p_farm uuid, p_category text, p_name text, p_brand text, p_feed_number integer, p_quantity numeric, p_unit text, p_package_weight numeric, p_package_unit text, p_price numeric, p_feed_code text, p_record_date date)":["09d0bb4d097890d7e58b6556d6f77a2b"]},"triggers":{"auth.users.on_auth_user_created":["4ce76d90af63eb1fdc268d4fcd980459"],"public.farms.farms_set_updated_at":["301672f9b103337935640144a2688f7e"],"public.ponds.ponds_audit_boundary":["884064b925258d4ea8f1c3ccb6b33eaa"],"public.ponds.ponds_set_updated_at":["ec1359a5d54705b273b1dee5aff80fd5"],"public.ponds.capture_initial_stock":["7b0c83f88a7e4b08a8f3e85f51151417"],"public.ponds.reset_workspace_write":["c9d95be893013a823028d2b6e95d3607"],"public.farms.validate_farm_timezone":["d79aa2636580117ee74872189732a416",null],"public.farms.protect_reset_workspace":["6e3606abecf692d1dbe1b300814e6498"],"public.ponds.pond_location_pin_audit":["61181a4d1e2931aaad69c7e4280f86df"],"public.ponds.ponds_validate_boundary":["05d5fd6ad3cfbf9cc4e919bc6185e227"],"public.count_samples.keep_record_pond":["9609158dccbbb175fdd4b773edc8369f",null],"public.reviews.reviews_set_updated_at":["d4a3cf21f0214942edfb950e41deb004"],"public.ponds.pond_location_pin_touched":["65b5f1890a8903aab4b55941783f0085"],"public.ponds.zzz_capture_pond_activity":["61d841690f035fe27af430e7e4b5a280"],"public.harvests.harvests_set_updated_at":["48aa4f4a09dd5b32651f1ecfb44c9494"],"public.profiles.profiles_set_updated_at":["281c1755d3f004d26745b890a38649af"],"public.audit_logs.store_activity_capture":["3b6c5d0caf7eafe7e36578ecf394aa28"],"public.audit_logs.store_activity_details":["22e6b188a55b47e1ca159f7dd9da1859"],"public.buyer_profiles.buyer_mobile_valid":["194941b610b8e869a97012bcde9ca576"],"public.count_samples.nursery_count_start":["1c6380fe6b9711383129dd2913f69645"],"public.farms.clear_deleted_farm_metadata":["67e291898afbbb0316c9fc1f30b51dbb"],"public.ponds.remember_farm_record_origin":["ce5a384f9aa2bafe4cc8bc7599cb33ee"],"public.count_samples.zz_sampling_revision":["910e9e0accebfd97c40afee06607d6a7"],"public.ponds.pond_location_boundary_audit":["2ecfaaaf490a64e80164718989f21302"],"public.ponds.revoke_inactive_pond_sharing":["bbf25cd1ec52f4f7300715a132be1f98"],"public.count_samples.reset_workspace_write":["42544c2bd4c96ab8198d8a4a45d219b4"],"public.harvests.nursery_deal_harvest_start":["97eabd39e3abaaa28b34a9e7b951b6ec"],"public.store_pl_records.store_lifecycle_pl":["625ead0d4fa1f157ead21bd4bdff9935"],"public.harvests.remember_farm_record_origin":["423cc55b2754b80f6315358f7323ef78"],"public.pond_feed_entries.nursery_feed_start":["dc051fc4707adebd1f39c96a8c3db11d"],"public.count_samples.a_bind_feed_record_crop":["98249a0c5a9518dd6ab31e91c1f9aac0"],"public.inventory_usage.reset_workspace_write":["2df20c6dbfa8f27a8b3b1872d23582e8"],"public.manual_expenses.nursery_expense_start":["7c47c62752c8c646355f928c4f0618c6"],"public.manual_expenses.reset_workspace_write":["ad98f8fffc4a02dea9b789c5570ace5d"],"public.ponds.pond_location_boundary_validate":["5fca62c65adc76bc15a30e8d885a8a1c"],"public.ponds.prevent_duplicate_pond_identity":["d77a6dc9c9395574ef4895e213d8bc35",null],"public.buyer_deals.buyer_deals_set_updated_at":["cdb1f6a5fb09458c622b68b4ef390623"],"public.pond_crop_cycles.reset_workspace_write":["c514674b6bf4797970ff53486a89309e"],"public.pond_feed_day_details.keep_record_pond":["639937491fbbd6f9791ab48a7a6bdec3",null],"public.pond_feed_entries.inventory_feed_guard":["8df7117cc06ca35d39b9fa0b937c5a2f"],"public.pond_feed_entries.store_lifecycle_feed":["7f151a2c6bb6061beb433ab2daffd6c6"],"public.pond_tray_checks.reset_workspace_write":["06b08fb12b0b4df53d421395a408fe96"],"public.pond_water_reports.nursery_water_start":["c028ea3ed236cc5ba35203abf6f5881f"],"public.store_pl_records.capture_store_pl_cost":["ee924545b63858e1019363f37ee96662"],"public.store_pl_records.reset_workspace_write":["162cf20b1dd6a02a8a53ec839f39c2e6"],"public.buyer_deals.remember_farm_record_origin":["f5270fb6e0866be2ad7b5b9f6c48af7c"],"public.count_samples.zzz_capture_pond_activity":["01ea7bf6321e552378ebc23e317bda15"],"public.harvests.capture_pond_cycle_record_link":["b98bcf5c4faac26e7ae86c0addec430f"],"public.pond_crop_cycles.set_cycle_registration":["8de70fd778854ed0fa3e38400d84894f"],"public.pond_feed_entries.reset_workspace_write":["a8a9e5285e934dbfa04b096bc611a956"],"public.store_pl_records.store_activity_capture":["ee30afb24d7975e2deb5ac642aed1851"],"public.store_pl_records.store_activity_details":["ef57713d2941986a65785eb00497d23a"],"public.buyer_prices.buyer_prices_set_updated_at":["0e88498a28102ef951b504fb1be454f5"],"public.count_samples.pond_count_refresh_biomass":["f2e1b79c761733759bc89ee31c95d043"],"public.count_samples.require_stocking_for_count":["a3aa85081988dd20a008ee09f404e7ff"],"public.count_samples.validate_count_sample_date":["0d4197b7aad5ffe8a9cfc576e7c69fcd"],"public.farm_members.farm_members_set_updated_at":["e8f517469f87051862b1fed36c7a63c7"],"public.farm_members.remember_farm_record_origin":["4b4c1a64a02d42ecc469ca6f8adb444c"],"public.inventory_products.reset_workspace_write":["80addd9c7c6aae62d1e010800a001c6e"],"public.inventory_receipts.reset_workspace_write":["a685a0a65c3cafa60f1a49bff54a43bb"],"public.inventory_removals.reset_workspace_write":["ddcf02738f2c7cd14b576dace4af41ee"],"public.manual_expenses.protect_store_pl_expense":["656e6e6c04bf52af47273cef5524b072"],"public.pond_vibrio_reports.nursery_vibrio_start":["24a1d57595a5499e3401b49d71720661"],"public.pond_water_reports.reset_workspace_write":["1a5fff7100532bd907d28553dba08fb4"],"public.pond_water_reports.validate_quick_record":["2cd407ff13f459ecd067b5f3e0a252cc"],"public.ponds.prevent_duplicate_active_pond_name":["d8fa24884473e90f980a2f2670ff8d95"],"public.count_samples.remember_farm_record_origin":["d68a49615a254d0b03c059a98b22869e"],"public.inventory_products.store_activity_product":["d3c7f69958019583f2b129ffc32d75c7"],"public.inventory_receipts.store_activity_capture":["ef2818c5817d8fd9dc7c0b0947e2ae52"],"public.inventory_receipts.store_activity_details":["4431f6713863a131bba8e6af52238ea7"],"public.inventory_removals.store_activity_capture":["4780cca5f10b413f371572619c4308ea"],"public.inventory_removals.store_activity_details":["270247e961410e0e9d16b913740bfcf0"],"public.manual_expenses.zzz_capture_pond_activity":["148b1627ecf373ebc0d18df535927c6f"],"public.pond_crop_cycles.assign_pond_cycle_number":["22f84078eadc5674e2aad2176b16d87d"],"public.pond_crop_cycles.zz_bind_pond_preparation":["24f6decc7f6605cf8f69bd127b8ca970"],"public.pond_cycle_counters.reset_workspace_write":["eb0ad226074ff76a0a86fa8c2a25864f"],"public.pond_feed_entries.a_bind_feed_record_crop":["eeb86a6c6e2ae531e730e0cb0fbde47d"],"public.pond_seed_stockings.one_stocking_per_crop":["1a2aded243653bd7e9dea0dbc990cf0f"],"public.pond_seed_stockings.reset_workspace_write":["8d01d5ab3fe1ad0c3ef4b8b6a3c6fbfb"],"public.pond_vibrio_reports.reset_workspace_write":["385e19fcdff91461772742024f637ba1"],"public.ponds.remember_deleted_farm_record_origin":["7a65a32020c65ce431fa36728a20bcbd"],"public.store_pl_records.remember_pl_purchase_use":["e30ba45081397c8f113180f6c3c2d603"],"public.count_samples.count_samples_set_updated_at":["6c840702478d895375ab5054a7e902ce"],"public.farm_reset_requests.store_activity_capture":["5d62084b3a05d14a79040b519071bab8"],"public.farm_reset_requests.store_activity_details":["172c2341f0e51bb580e4c78b5d1dc664"],"public.feed_products.feed_products_set_updated_at":["11733a0b8e992007d9b391f0845458ad"],"public.inventory_products.normalize_store_variant":["2fcb4ca0fc368c7e5384795eff446e71"],"public.inventory_receipts.inventory_restock_total":["8ba7f738c23fe0027463e6c07c0e1d80"],"public.inventory_receipts.store_lifecycle_receipt":["6fa16fefa7750deab6b1095d09b07156"],"public.pond_crop_cycles.zzz_capture_pond_activity":["745e65fdb93a3e2fa1a725aa5871b593"],"public.pond_harvest_records.nursery_harvest_start":["52af75a3cc5bb1cc7c745c8132635b72"],"public.pond_harvest_records.reset_workspace_write":["58f6400372ccc13390c70408149d97ae"],"public.pond_harvest_records.validate_quick_record":["03c4fbb630f7959ff806edcbcb05e2b4"],"public.pond_tray_checks.zzz_capture_pond_activity":["b137c72e9b1d4889a205c4c5db5bed60"],"public.pond_vibrio_reports.validate_vibrio_report":["02c7f682ad788419f2c973b28af238f8"],"public.store_pl_records.store_pl_record_immutable":["4160617cb2df3585b1b3daf8da4e7a72"],"public.count_samples.invalidate_sampling_estimates":["80a4f39ff75a27ff06990fc8bbec5a77"],"public.harvest_invites.remember_farm_record_origin":["ed5e855f8fbffce1dad9fcb172e9b28e"],"public.inventory_usage.remember_farm_record_origin":["3afe42b3f3a309fcb6505fb9bcd12dea"],"public.manual_expenses.remember_farm_record_origin":["32820ef0616c536b4a27e7aa477c9157"],"public.pond_feed_day_details.reset_workspace_write":["9224a824da5be16c88bd8d53f67843fd"],"public.pond_feed_entries.pond_feed_refresh_biomass":["006ba5b29c9cfeba60024cba6273cb6b"],"public.pond_feed_entries.require_stocking_for_feed":["a634da3e19422cef950970a9bfd10cc7"],"public.pond_feed_entries.zzz_capture_pond_activity":["7c2e874e78f9d7f32f3189795aecf787"],"public.pond_metric_snapshots.reset_workspace_write":["4ddde67ffb61f46b1ce78cbea431431d"],"public.seed_agreements.remember_farm_record_origin":["38816f955b2aa850dab4f11e04e4fc14"],"public.store_pl_records.store_activity_edit_values":["f164f23a5d64ff92330460d2c714ef8e"],"public.buyer_profiles.buyer_profiles_set_updated_at":["a258358133e2850c37a8b3ce3650e631"],"public.count_samples.capture_pond_cycle_record_link":["4cdcea4f83f410d69bcbf6e81576f68c"],"public.farm_invitations.remember_farm_record_origin":["8b2d4efabfb09d2f6edd678c35537a78"],"public.harvest_messages.remember_farm_record_origin":["650f02db0ac2afa3d0d1ae55d8372b3d"],"public.harvests.remember_deleted_farm_record_origin":["9d7dd6e45e79d63ecaad2ed382439774"],"public.inventory_usage.zz_store_usage_purchase_date":["066896e6cdde7ec0fc43c5785aa9dc39",null],"public.manual_expenses.a00_pond_preparation_context":["0f047d385913c4b810bf5798867c14d4"],"public.manual_expenses.validate_daily_other_expense":["dbd2904d4c468c84938da19d6be5aa19"],"public.manual_expenses.zz_reconcile_nursery_expense":["d40c21ed353424b97be27726d02702b4"],"public.pond_crop_cycles.remember_farm_record_origin":["0c813a99f6ab13685858d9fad985b78a"],"public.pond_feed_day_details.nursery_feed_day_start":["55ea12a97944e452d937a8596746163c"],"public.pond_feed_entries.protect_inline_feed_ledger":["fc9128d4d644de976c7056d03a864887"],"public.pond_feed_entries.require_store_feed_product":["2b280b80fee6a1ee77418572ab07499d"],"public.pond_tray_checks.remember_farm_record_origin":["64b2be3d00e4d03f5e4b22cb090b06ff"],"public.pond_water_reports.zz_guard_daily_lab_report":["d8e4469092cb9d52a174b1747d0fda41"],"public.pond_water_reports.zzz_capture_pond_activity":["e730cf6ee6359d056fa922b1e23dd2d2"],"public.store_pl_records.remember_farm_record_origin":["4570c294787fe07921ea2a31ba32939c"],"public.inventory_products.store_lifecycle_definition":["5081ed12f714e277ea5e05517548278b"],"public.inventory_receipts.store_activity_edit_values":["c1c8783ae884f233a2470d9e96af680b"],"public.inventory_removals.store_activity_edit_values":["4c9b03e28ab011f9639df7da1e8977d4"],"public.pond_feed_day_details.a_bind_feed_record_crop":["9209b41db423a4dfa98993f35d51b011"],"public.pond_feed_entries.remember_farm_record_origin":["f61076b4210baf832bb88a93ff234018"],"public.pond_preparations.remember_farm_record_origin":["07286c22e12cfdab8fa20346bd513944"],"public.pond_seed_stockings.zzz_capture_pond_activity":["ea0a25ac18556b3d3b5fba5269d238d5"],"public.pond_tray_checks.prevent_deleted_tray_restore":["ad2563886fbf337abe89a83208324e14"],"public.pond_vibrio_reports.zz_guard_daily_lab_report":["a2ec15761dd7461b2a6de42c6b2ed183"],"public.pond_vibrio_reports.zzz_capture_pond_activity":["c1a34caacce12b92c96a74e73c45801f"],"public.community_answers.community_lock_replied_posts":["125ec51d7f65a155d39881643ce31557"],"public.harvests.zzz_protect_pond_cycle_history_record":["183917c95849c256e7d615b674118a51"],"public.inventory_products.remember_farm_record_origin":["717090f56289dd8b326196312d0a5c7d"],"public.inventory_receipts.inventory_addition_snapshot":["e97e69886d3a1f5e8f3b49ed8b7f4165"],"public.inventory_receipts.remember_farm_record_origin":["1f5c40e1965d13c91dccba5ac0ecb969"],"public.inventory_removals.remember_farm_record_origin":["d5c1a9785e46a1258b91eb553a88135d"],"public.manual_expenses.capture_pond_cycle_record_link":["ca17ae5a9b601f11f8e3ae930624a742"],"public.pond_application_entries.reset_workspace_write":["3a9d52cb48c3d0e58519dc6d74732a0b"],"public.pond_growth_observations.reset_workspace_write":["2d31244f43af2d07bf1a44e91436c722"],"public.pond_harvest_records.zzz_capture_pond_activity":["e27bb929b2f07efd6621fa837066d64f"],"public.pond_water_reports.remember_farm_record_origin":["303db78f25d66b18921983ea67531a5e"],"public.seed_agreements.seed_agreements_set_updated_at":["3d309f0d6a1b3ff1d5f49424b080a683"],"public.buyer_deals.remember_deleted_farm_record_origin":["86cc9b50b2e3f5a5bd61b6a9af3b93ee"],"public.harvest_submissions.remember_farm_record_origin":["f9e05b2ed87bf9aca15906e463376d0f"],"public.pond_feed_day_details.validate_feed_day_details":["3d648a9630e4cee0b58e2a312dff4d24"],"public.pond_feed_day_details.zzz_capture_pond_activity":["fcfda05349af004820460b8116ac2315"],"public.pond_seed_stockings.remember_farm_record_origin":["3ebe3c6a0e952034e6ac2d4758d1b92a"],"public.pond_vibrio_reports.remember_farm_record_origin":["d5639c357657faff57dd8817f27c3c6f"],"public.pond_water_reports.a00_pond_preparation_context":["dec8c4f5eedcdc754ff7d3746199a7d7"],"public.store_lifecycle_requests.store_activity_capture":["51bace20591a94d7a218ce0d225ea987"],"public.store_lifecycle_requests.store_activity_details":["5ba5b496049168d95b18eecfeb41057e"],"public.store_purchase_deletions.store_activity_capture":["dd89e6a9070e4cb6c54e918fa4f23768"],"public.store_purchase_deletions.store_activity_details":["424804cd18e278a6d48e11c724fbbd00"],"public.farm_invitations.farm_invitations_set_updated_at":["bdd14fe58cb18f4ddbd7d9002da1b5b6"],"public.farm_members.remember_deleted_farm_record_origin":["a5a25a0b09ff46da39586058b35fa217"],"public.inventory_allocations.store_lifecycle_allocation":["01452f2544e9504ef0198fc7db164c1d"],"public.inventory_receipts.track_store_product_selection":["d4a7f9270d3502667ec07b832148dcb3"],"public.pond_application_entries.nursery_treatment_start":["82f5be47c7ed6a3da5ca57c1f58d31dd"],"public.pond_feed_entries.capture_pond_cycle_record_link":["134a262ac187c682323b67fa5ce77781"],"public.pond_feed_entries.prevent_deleted_record_restore":["f19ae21b0a6cad05c51afe9ada3c766a"],"public.pond_harvest_records.remember_farm_record_origin":["a8e9ed6fea2e5f03e17a9133a6d712b4"],"public.pond_nursery_transfers.inherit_nursery_crop_name":["e102e414aa0be518ecb931770c2cf773"],"public.pond_nursery_transfers.nursery_batch_inheritance":["e1660ab25eaf3dd5bd208e9391b652b6"],"public.pond_nursery_transfers.zzz_capture_pond_activity":["222d59434c5c71cfc87b75565f096b5f"],"public.pond_vibrio_reports.a00_pond_preparation_context":["9e4610353a95c1f85e0211fc8b1d5180"],"public.store_entry_edit_requests.store_activity_capture":["75b81e38ddd9c95886749220666c44c2"],"public.store_entry_edit_requests.store_activity_details":["dee65715c43552b309c24e6915de1b0f"],"public.count_samples.remember_deleted_farm_record_origin":["956765d49176cb84eeaba38936631eca"],"public.harvest_finalizations.remember_farm_record_origin":["9b6162c19b9d5ea3f2ee7105a841f3f5"],"public.harvest_opportunities.remember_farm_record_origin":["b9c5dd6de8bbc8eb4a29c829b6552192"],"public.inventory_allocations.remember_farm_record_origin":["0933d0a1e27ccda07f5806aa0f13953f"],"public.inventory_products.store_activity_product_details":["7b65f6fbfbcdef5194113e0a51eb850b"],"public.inventory_receipts.zz_store_receipt_purchase_date":["c83aacfb995aff16258e9fcd6d135144",null],"public.pond_crop_cycles.bind_initial_pond_cycle_expenses":["1682fee1094bc828ce844b51a638121f"],"public.pond_crop_cycles.revoke_closed_pond_cycle_sharing":["e6025fb163dae654c3e2fdb6401ef93a"],"public.pond_harvest_records.zz_guard_harvest_observation":["cb8456fb0384b6652a31107f20470a7d"],"public.pond_metric_snapshots.remember_farm_record_origin":["9eda0e041e0ddf5cfc3e51e434e2df3d"],"public.pond_seed_stockings.attach_store_pl_stocking_cost":["dbb5d8b0206b4c442d39e315ba599930"],"public.seed_pond_allocations.remember_farm_record_origin":["e278e8ce9ceacd7f9c925a8977a90a75"],"public.hatchery_profiles.hatchery_profiles_set_updated_at":["08a7802470054d0ce9c39d75c85ed54b"],"public.inventory_receipts.remember_inventory_purchase_use":["fe6c1847fddab6abdec12f00fdff8022"],"public.pond_application_entries.inventory_treatment_guard":["76c49c1b801eab31d05d20124442e96d"],"public.pond_application_entries.store_lifecycle_treatment":["e8cb03d57ab98e60202d0979eef29fb8"],"public.pond_application_entries.validate_treatment_record":["66ef32b5f51f5c10cd1a56bb07e6ed69"],"public.pond_application_entries.zzz_capture_pond_activity":["4bc393a44ea06baaf35e3cc5de2f8a20"],"public.pond_cycle_edit_requests.pond_cycle_edit_immutable":["fd22e3a153193105791a856403c9031a"],"public.pond_feed_entries.pond_feed_entries_set_updated_at":["89012d6823325acb8e9d352146159b96"],"public.pond_nursery_transfers.remember_farm_record_origin":["45c0dc9470f60d5a04bd9a9b3cdb5925"],"public.pond_tray_checks.validate_feeding_tray_observation":["5d818a0a4aec57fd1f2b734acc8ef9cc"],"public.count_samples.zzz_protect_pond_cycle_history_record":["3fd2e4f86852b6faaf53b152fd12037c"],"public.harvest_invites.remember_deleted_farm_record_origin":["20a59babe7d8e8e54057352743f8031f"],"public.inventory_usage.remember_deleted_farm_record_origin":["59d3fac72199a438936778bf224fb362"],"public.manual_expenses.remember_deleted_farm_record_origin":["accadb36621afa66e744d245d2c750c8"],"public.pond_water_reports.validate_water_report_parameters":["fd478ed741251039d5f83a06364df608"],"public.seed_agreements.remember_deleted_farm_record_origin":["7726e9ff2052254420861bcaa9dd834a"],"public.store_pl_cost_movements.remember_farm_record_origin":["4e3223fb82c992e3236275f7fcb8a23d"],"public.farm_invitations.remember_deleted_farm_record_origin":["53f099c1a79eecd7ce809273cdc3bcce"],"public.farmer_report_selections.remember_farm_record_origin":["13a10e604833c31c7622dd40dfbc71af"],"public.harvest_messages.remember_deleted_farm_record_origin":["89e41bafbf07acfc89a862519a0d9e77"],"public.pond_application_entries.remember_farm_record_origin":["a92243b5cddd33eea3b7ef12b882b255"],"public.pond_crop_cycles.remember_deleted_farm_record_origin":["375d61f9bfe5c5a798fa7d45508c66ed"],"public.pond_cycle_edit_requests.remember_farm_record_origin":["9b27baeb885f638fc84a8d69facfcd64"],"public.pond_feed_day_details.capture_pond_cycle_record_link":["a1ec1376b8723d97a22a8f4d1c5f1503"],"public.pond_growth_observations.remember_farm_record_origin":["921783473b731850f4edaabf9f9bdf19"],"public.pond_tray_checks.remember_deleted_farm_record_origin":["1270b28af73fef1627815217700820b7"],"public.store_lifecycle_requests.remember_farm_record_origin":["0a35758efa7e09bf665c21d97e1ccc65"],"public.store_pl_records.remember_deleted_farm_record_origin":["cc492c9df1b8d88f96bcacf418579dba"],"public.farm_member_pond_access.validate_farm_pond_assignment":["b0f9b5e5adc9a76b333ce44dacbe8a95",null],"public.manual_expenses.zzz_protect_pond_cycle_history_record":["a40c84b6b8b8dd50115cb28ff0843107"],"public.pond_application_entries.a00_pond_preparation_context":["ed8e5f062d898178a4506963ec802e6a"],"public.pond_feed_entries.reconcile_nursery_feed_entry_change":["f7ba2583730dbedcda5da8270cf8e329"],"public.pond_feed_entries.remember_deleted_farm_record_origin":["310f13d60f1e8a8b1186366e449a0b93"],"public.pond_preparations.remember_deleted_farm_record_origin":["1ade35b614abf06b45c12d53451fae1f"],"public.reference_shrimp_prices.reference_price_list_tracking":["14705549233563af5c9154eea7b9d6c4"],"public.store_entry_edit_requests.remember_farm_record_origin":["402597a0667b64d48eaaea1d18d1b8ae"],"public.store_pl_records.prevent_deleted_store_purchase_reuse":["eb69523b15705b81b3ff91c2c1d765c8"],"public.store_pl_removal_requests.remember_farm_record_origin":["c65738353a0f3b57c62ca7ed6c630176"],"public.inventory_products.remember_deleted_farm_record_origin":["b9c34d80343946120693a3bfb0e31ec4"],"public.inventory_receipts.remember_deleted_farm_record_origin":["b8f929b7a3654bb283af86aac8ad05b3"],"public.inventory_removals.remember_deleted_farm_record_origin":["b479b02e6e61bbe5956af85193a534fb"],"public.pond_feed_entries.reconcile_nursery_store_entry_change":["bae80a515f88f19619fd947a499a4343"],"public.pond_tray_checks.zzz_protect_pond_cycle_history_record":["459bea8547c12f13e64786fa99a57766"],"public.pond_water_reports.remember_deleted_farm_record_origin":["76b15735ec3ac056d2777a3943758a84"],"public.harvest_submissions.remember_deleted_farm_record_origin":["cb5604c561d9c3251cc015f581adac26"],"public.inventory_allocations.zz_store_allocation_purchase_date":["ec565006d2e0e77f9065ac20d81e4ba4",null],"public.inventory_receipts.inventory_product_restore_with_stock":["8f833c7e6e8263f2959c636081023e66"],"public.inventory_receipts.prevent_deleted_store_purchase_reuse":["6af215d646c8338730b86cb288004b89"],"public.pond_application_entries.capture_pond_cycle_record_link":["c082613f847c71a606a0fa344510fff4"],"public.pond_application_entries.prevent_deleted_record_restore":["631940a6a0080a5f224721ea4571c026"],"public.pond_feed_entries.zzz_protect_pond_cycle_history_record":["5e0ef3e11847d60d09ee35c5ce96f5ec"],"public.pond_seed_stockings.remember_deleted_farm_record_origin":["ba63e5b9a77fc37dcc69f8070e845c29"],"public.pond_vibrio_reports.remember_deleted_farm_record_origin":["54c34394546831e1269d12b1e45d4b45"],"public.pond_application_entries.require_store_treatment_product":["ee543fdda30075279f2670284a3eb436"],"public.pond_harvest_records.remember_deleted_farm_record_origin":["ee37c305ed00fb5bf79bf6f6a3a321b4"],"public.pond_water_reports.zzz_protect_pond_cycle_history_record":["5307eb2e5f4061af2ce53d122d91fb5d"],"public.store_pl_cost_movements.store_pl_cost_movement_immutable":["c44832d5425498ed51f41560e59b98bb"],"public.harvest_finalizations.remember_deleted_farm_record_origin":["6d30bff58f4e62fade745afdcbb66d99"],"public.harvest_opportunities.remember_deleted_farm_record_origin":["13318503e084e092f4b33ee901b83f1e"],"public.inventory_allocations.remember_deleted_farm_record_origin":["f770921ed37dc700773b7ca5b393afc8"],"public.inventory_removal_allocations.remember_farm_record_origin":["30d6741ceba89df75cfc63e3fd560e7f"],"public.pond_application_entries.require_stocking_for_application":["58a806c86d3fa69c2c3fa069ea409883","6290effed57938590fcecdbaae02bc67"],"public.pond_application_entries.set_pond_application_recorded_at":["fe35986f9a5fe110a1e77ae58d30230a",null],"public.pond_metric_snapshots.remember_deleted_farm_record_origin":["77087c1d85d6b432bacec56b3e1a8077"],"public.pond_seed_stockings.zzz_protect_pond_cycle_history_record":["6816a18e5b2014e67beb469eeb777479"],"public.pond_vibrio_reports.zzz_protect_pond_cycle_history_record":["fb2bf74a5f9b179c0918a348a39eef7b"],"public.seed_pond_allocations.remember_deleted_farm_record_origin":["799417a750d41e2cda049462915e0f67"],"public.pond_harvest_records.zzz_protect_pond_cycle_history_record":["a4c33d3eef5ec2cd56b892feb0ea2df9"],"public.pond_nursery_transfers.remember_deleted_farm_record_origin":["a40fb8c0c3921fe1bc01231727ba2543"],"public.pond_nursery_transfers.zz_move_preparation_to_nursery_crop":["2e9aebcd14c1f7a53e724bb50db02e92"],"public.pond_feed_day_details.zzz_protect_pond_cycle_history_record":["219162763e66cea6bfb1fdf1caeaf6fc"],"public.store_pl_cost_movements.remember_deleted_farm_record_origin":["3cdcc977b398b50096bdfc8134f26541"],"public.farmer_report_selections.remember_deleted_farm_record_origin":["1e309e93b6ab41407d1dea1599279f0f"],"public.pond_application_entries.remember_deleted_farm_record_origin":["3de20c7f262f009c48a2bcfb278b51bd"],"public.pond_cycle_edit_requests.remember_deleted_farm_record_origin":["f652829050a207a5ef94ff00188ff1f6"],"public.pond_growth_observations.remember_deleted_farm_record_origin":["e0dd6ee655e7b5d25673cec1cd21d9c7"],"public.store_lifecycle_requests.remember_deleted_farm_record_origin":["5bbf8a38f11d8e9fce18619831fe4d5a"],"public.store_pl_removal_requests.store_pl_removal_request_immutable":["b6b7a7e4fe21146cc626af6c37652e74"],"public.pond_application_entries.reconcile_nursery_store_entry_change":["42a749699d795458631f9c4e4d68a84c"],"public.pond_nursery_transfer_allocations.remember_farm_record_origin":["59a6700094b6a23b81927b0a9ea747f8"],"public.store_entry_edit_requests.remember_deleted_farm_record_origin":["9e46fcc51073132f2989de81eb2f8e8e"],"public.store_pl_removal_requests.remember_deleted_farm_record_origin":["ca9fd81f1ba42393c276faea191d4a19"],"public.pond_application_entries.zzz_protect_pond_cycle_history_record":["310de2bff9e9888a4a7ba4d9591fd3bb"],"public.inventory_removal_allocations.store_lifecycle_removal_allocation":["80af8efcf0da2b40b4b2e3e0ab51782d"],"public.pond_application_entries.pond_application_entries_set_updated_at":["0e16da5edf4c8c00475c36a54958e602"],"public.inventory_removal_allocations.remember_deleted_farm_record_origin":["82480aa69840f34691ddf004e1942e35"],"public.application_catalog_items.application_catalog_items_set_updated_at":["cfff44a9d0183d72b61c5f50f71f2386"],"public.pond_nursery_transfer_allocations.remember_deleted_farm_record_origin":["c5173007262a85057c600079efd75fee"]}}'::jsonb; actual jsonb;
 section text; item record; actual_hash jsonb;
BEGIN
 with table_shapes as (
 select c.relname,
  md5(string_agg(concat_ws('|',a.attname,format_type(a.atttypid,a.atttypmod),
    a.attnotnull::text,coalesce(pg_get_expr(d.adbin,d.adrelid),'')),';' order by a.attnum)) shape_hash,
  string_agg(a.attname,',' order by a.attnum) columns
 from pg_class c join pg_namespace n on n.oid=c.relnamespace
 join pg_attribute a on a.attrelid=c.oid and a.attnum>0 and not a.attisdropped
 left join pg_attrdef d on d.adrelid=c.oid and d.adnum=a.attnum
 where n.nspname='public' and c.relkind in ('r','p')
 group by c.relname
), app_functions as (
 select format('%I(%s)',p.proname,pg_get_function_identity_arguments(p.oid)) signature,
  md5(concat_ws('|',p.prosrc,pg_get_function_arguments(p.oid),
   pg_get_function_result(p.oid),p.prosecdef::text,p.provolatile::text,
   array_to_string(p.proconfig,','))) definition_hash
 from pg_proc p join pg_namespace n on n.oid=p.pronamespace
 where n.nspname='public' and p.prokind in ('f','p')
 and not exists(select 1 from pg_depend d where d.classid='pg_proc'::regclass
   and d.objid=p.oid and d.deptype='e')
), trigger_shapes as (
 select n.nspname||'.'||c.relname||'.'||t.tgname name,
  md5(pg_get_triggerdef(t.oid)||'|'||t.tgenabled::text) definition_hash
 from pg_trigger t join pg_class c on c.oid=t.tgrelid
 join pg_namespace n on n.oid=c.relnamespace
 where not t.tgisinternal and n.nspname in ('public','auth')
)
select jsonb_build_object(
 'report_version',1,
 'database_version',current_setting('server_version'),
 'tables',coalesce((select jsonb_object_agg(relname,
   jsonb_build_object('hash',shape_hash,'columns',columns)) from table_shapes),'{}'::jsonb),
 'functions',coalesce((select jsonb_object_agg(signature,definition_hash) from app_functions),'{}'::jsonb),
 'triggers',coalesce((select jsonb_object_agg(name,definition_hash) from trigger_shapes),'{}'::jsonb),
 'extensions',coalesce((select jsonb_object_agg(e.extname,jsonb_build_object(
   'schema',n.nspname,'version',e.extversion))
   from pg_extension e join pg_namespace n on n.oid=e.extnamespace),'{}'::jsonb),
 'migration_history_table_present',to_regclass('supabase_migrations.schema_migrations') is not null
) INTO actual;
 FOREACH section IN ARRAY ARRAY['tables','functions','triggers'] LOOP
  FOR item IN SELECT key,value FROM jsonb_each(expected->section) LOOP
   actual_hash := coalesce(CASE WHEN section='tables' THEN actual->section->item.key->'hash'
     ELSE actual->section->item.key END,'null'::jsonb);
   IF NOT item.value @> jsonb_build_array(actual_hash) THEN
    RAISE EXCEPTION 'BlueTrace schema check failed for %: %. No partial upgrade has been committed.',section,item.key
      USING ERRCODE='55000';
   END IF;
  END LOOP;
 END LOOP;
END $verify$;


-- An extra permissive policy can reopen access even after known policies are fixed.
DO $policies$ DECLARE unexpected text; BEGIN
 SELECT schemaname||'.'||tablename||'.'||policyname INTO unexpected
 FROM pg_policies WHERE schemaname='public' AND '["farms","ponds","reviews","harvests","profiles","audit_logs","feed_rules","pond_stars","buyer_deals","feed_prices","pond_blocks","buyer_prices","farm_members","count_samples","feed_products","notifications","safety_events","buyer_profiles","expert_answers","harvest_awards","community_likes","harvest_invites","inventory_usage","manual_expenses","seed_agreements","community_photos","expert_questions","farm_invitations","harvest_messages","pond_crop_cycles","pond_tray_checks","store_pl_records","community_answers","community_reports","growth_benchmarks","hatchery_profiles","platform_settings","pond_cycle_shares","pond_feed_entries","pond_preparations","shared_pond_stars","inventory_products","inventory_receipts","inventory_removals","pond_block_members","pond_water_reports","buyer_join_requests","community_questions","farm_record_origins","farm_reset_requests","harvest_submissions","pond_cycle_counters","pond_seed_stockings","pond_vibrio_reports","pond_activity_events","pond_harvest_records","growth_benchmark_days","harvest_finalizations","harvest_opportunities","inventory_allocations","pond_feed_day_details","pond_metric_snapshots","reference_price_lists","seed_pond_allocations","store_activity_events","community_restrictions","hatchery_join_requests","inventory_stock_totals","pond_nursery_transfers","farm_feed_catalog_links","farm_member_pond_access","pond_cycle_record_links","reference_shrimp_prices","store_pl_cost_movements","farmer_report_selections","pond_application_entries","pond_cycle_edit_requests","pond_growth_observations","pond_share_lookup_limits","store_lifecycle_requests","store_purchase_deletions","application_catalog_items","farm_reset_deletion_scope","store_entry_edit_requests","store_pl_removal_requests","hatchery_species_availability","inventory_removal_allocations","pond_share_successful_lookups","pond_nursery_transfer_allocations"]'::jsonb ? tablename
   AND NOT '["public.reviews.reviews_read","public.farms.farms_owner_insert","public.farms.farms_owner_update","public.ponds.ponds_owner_insert","public.farms.farms_member_select","public.ponds.ponds_member_select","public.ponds.ponds_member_update","public.safety_events.safety_read","public.buyer_profiles.buyers_read","public.farms.technician_exclusion","public.feed_rules.feed_rules_read","public.pond_crop_cycles.crop_read","public.audit_logs.audit_admin_read","public.expert_answers.answers_read","public.feed_rules.feed_rules_admin","public.harvest_invites.invite_read","public.pond_tray_checks.quick_read","public.feed_prices.feed_prices_read","public.reviews.reviews_owner_update","public.reviews.technician_exclusion","public.expert_answers.answers_create","public.feed_prices.feed_prices_admin","public.harvest_messages.message_read","public.harvests.harvest_participants","public.harvests.technician_exclusion","public.pond_tray_checks.quick_insert","public.pond_water_reports.quick_read","public.profiles.profiles_self_select","public.profiles.profiles_self_update","storage.objects.community_photo_read","storage.objects.technician_exclusion","public.buyer_deals.deals_participants","public.expert_questions.questions_read","public.feed_rules.technician_exclusion","public.harvest_awards.award_admin_read","public.pond_harvest_records.quick_read","public.pond_vibrio_reports.vibrio_read","public.pond_water_reports.quick_insert","storage.objects.community_photo_upload","public.buyer_deals.technician_exclusion","public.farm_members.members_owner_write","public.feed_prices.technician_exclusion","public.feed_products.feed_products_read","public.notifications.notifications_self","storage.objects.community_photo_cleanup","public.buyer_prices.buyer_prices_private","public.buyer_prices.technician_exclusion","public.expert_questions.questions_create","public.feed_products.feed_products_admin","public.hatchery_profiles.hatcheries_read","public.pond_harvest_records.quick_insert","public.pond_seed_stockings.stocking_read","public.pond_vibrio_reports.vibrio_insert","public.seed_agreements.seed_participants","public.count_samples.counts_member_insert","public.count_samples.counts_member_select","public.count_samples.counts_member_update","public.farm_members.members_member_select","public.feed_products.technician_exclusion","public.notifications.technician_exclusion","public.pond_preparations.preparation_read","public.buyer_profiles.buyer_contact_update","public.buyer_profiles.technician_exclusion","public.pond_feed_day_details.feed_day_read","public.community_likes.community_likes_read","public.inventory_usage.inventory_usage_read","public.pond_feed_entries.feed_member_select","public.seed_agreements.technician_exclusion","storage.objects.business logos owner delete","storage.objects.business logos owner insert","storage.objects.business logos owner update","public.hatchery_profiles.hatchery_self_write","public.pond_feed_day_details.feed_day_insert","public.pond_feed_day_details.feed_day_update","public.community_photos.community_photos_read","public.expert_answers.community_posting_block","public.growth_benchmarks.technician_exclusion","public.harvest_opportunities.opportunity_read","public.hatchery_profiles.technician_exclusion","public.manual_expenses.expenses_member_insert","public.manual_expenses.expenses_member_select","public.platform_settings.technician_exclusion","public.store_pl_records.store_pl_records_read","public.notifications.notifications_self_update","public.buyer_join_requests.technician_exclusion","public.community_answers.community_answers_read","public.community_reports.community_reports_read","public.expert_questions.community_posting_block","public.harvest_submissions.technician_exclusion","public.platform_settings.platform_settings_read","public.pond_seed_stockings.technician_exclusion","public.seed_pond_allocations.allocations_farmer","public.farm_invitations.invitations_owner_select","public.application_catalog_items.app_catalog_read","public.growth_benchmark_days.technician_exclusion","public.harvest_finalizations.technician_exclusion","public.inventory_products.inventory_products_read","public.inventory_receipts.inventory_receipts_read","public.inventory_removals.inventory_removals_read","public.seed_pond_allocations.technician_exclusion","storage.objects.business logos authenticated read","public.buyer_join_requests.buyer_join_request_read","public.hatchery_join_requests.technician_exclusion","public.pond_application_entries.apps_member_insert","public.pond_application_entries.apps_member_select","public.pond_application_entries.apps_member_update","public.community_questions.community_questions_read","public.pond_nursery_transfers.nursery_transfer_read","public.reference_shrimp_prices.technician_exclusion","public.reference_shrimp_prices.reference_prices_read","public.application_catalog_items.technician_exclusion","public.farmer_report_selections.report_selection_read","public.pond_metric_snapshots.metrics_financial_select","public.reference_shrimp_prices.reference_prices_admin","public.farm_member_pond_access.pond_access_owner_write","public.application_catalog_items.app_catalog_farm_write","public.harvest_finalizations.harvest_final_participants","public.inventory_allocations.inventory_allocations_read","public.reference_price_lists.reference_price_lists_read","public.farm_member_pond_access.pond_access_member_select","public.hatchery_join_requests.hatchery_join_request_read","public.community_restrictions.community_restrictions_read","public.hatchery_species_availability.technician_exclusion","public.inventory_stock_totals.inventory_stock_totals_read","public.harvest_submissions.harvest_submissions_participants","public.hatchery_species_availability.hatch_availability_read","public.growth_benchmarks.growth_benchmarks_authenticated_read","public.hatchery_species_availability.hatch_availability_write","public.pond_nursery_transfer_allocations.nursery_allocation_read","public.pond_growth_observations.pond_growth_observations_member_read","public.growth_benchmark_days.growth_benchmark_days_authenticated_read","public.inventory_removal_allocations.inventory_removal_allocations_read"]'::jsonb ? (schemaname||'.'||tablename||'.'||policyname) LIMIT 1;
 IF unexpected IS NOT NULL THEN
  RAISE EXCEPTION 'Unexpected policy on an application table: %. Review this policy before upgrading.',unexpected;
 END IF;
END $policies$;

ALTER TABLE public.farmer_report_selections ADD COLUMN IF NOT EXISTS filters jsonb;
ALTER TABLE public.pond_application_entries ALTER COLUMN application_date SET DEFAULT now();
CREATE OR REPLACE FUNCTION public.keep_record_pond()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
begin
  if new.pond_id is distinct from old.pond_id then
    raise exception 'A record cannot be moved to another pond' using errcode='42501';
  end if;
  return new;
end $function$
;
CREATE OR REPLACE FUNCTION public.has_app_data_access()
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select exists(select 1 from public.profiles where id=auth.uid()
    and status='ACTIVE' and user_type<>'TECHNICIAN')
$function$
;
CREATE OR REPLACE FUNCTION public.capture_pond_activity()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare b jsonb; a jsonb; r jsonb; p public.ponds; src text; key text; actor text;
 old_event public.pond_activity_events; related uuid; related_name text; kind text;
begin
 -- Only the private, transaction- and actor-bound reset scope suppresses logs.
 -- Normal deletions keep their snapshots; request flags cannot bypass logging.
 if tg_op='DELETE' and public.farm_reset_deleting(to_jsonb(old)) then return null; end if;
 if tg_op<>'INSERT' then b:=public.pond_activity_value(tg_table_name,to_jsonb(old)); end if;
 if tg_op<>'DELETE' then a:=public.pond_activity_value(tg_table_name,to_jsonb(new)); end if;
 r:=case when tg_op='DELETE' then to_jsonb(old) else to_jsonb(new) end;
 if coalesce(a,b) is null then return null; end if;
 -- A nursery transfer's stocking is its automatic counterpart, not another usage.
 if tg_table_name='pond_seed_stockings' and r->>'source_kind'='TRANSFER' then return null; end if;
 -- Empty default day metadata is created automatically when feed is saved.
 if tg_table_name='pond_feed_day_details' and
  not coalesce((a->>'fasting')::boolean,false) and nullif(a->>'notes','') is null and a->>'feeding_time' is null and
  not coalesce((b->>'fasting')::boolean,false) and nullif(b->>'notes','') is null and b->>'feeding_time' is null then
  return null;
 end if;
 if tg_op='UPDATE' and a is not distinct from b then return null; end if;
 if tg_table_name='ponds' then p.id:=(r->>'id')::uuid; p.farm_id:=(r->>'farm_id')::uuid; p.name:=r->>'name';
 elsif tg_table_name='pond_nursery_transfers' then
  select * into p from public.ponds where id=(r->>'source_pond_id')::uuid;
  related:=(r->>'destination_pond_id')::uuid; related_name:=r->>'destination_name_snapshot';
  if a is not null then a:=a||jsonb_build_object('source_pond',r->>'source_name_snapshot','destination_pond',related_name); end if;
  if b is not null then b:=b||jsonb_build_object('source_pond',to_jsonb(old)->>'source_name_snapshot',
   'destination_pond',to_jsonb(old)->>'destination_name_snapshot'); end if;
 else select * into p from public.ponds where id=(r->>'pond_id')::uuid;
 end if;
 -- Child cascades after deleting a pond must not create incomplete events.
 if p.id is null or p.farm_id is null then return null; end if;
 if a is not null then a:=a||jsonb_build_object('pond_name',p.name); end if;
 if b is not null then b:=b||jsonb_build_object('pond_name',case when tg_table_name='ponds' then to_jsonb(old)->>'name' else p.name end); end if;
 src:=coalesce(r->>'id',concat_ws(':',r->>'pond_id',r->>'crop_id',r->>'feed_date'));
 key:=txid_current()::text||':'||tg_table_name||':'||src;
 kind:=case tg_op when 'INSERT' then 'Add' when 'UPDATE' then 'Edit' else 'Delete' end;
 select * into old_event from public.pond_activity_events where event_key=key for update;
 if found then
  -- Several writes to one business row in a transaction make one final event.
  b:=old_event.before_value;
  if b is null and a is null then delete from public.pond_activity_events where event_key=key; return null; end if;
  kind:=case when b is null then 'Add' when a is null then 'Delete' else 'Edit' end;
  if a is not distinct from b then delete from public.pond_activity_events where event_key=key; return null; end if;
  update public.pond_activity_events set after_value=a,activity_type=kind,
   category=coalesce(a,b)->>'category',pond_name=p.name where event_key=key;
  return null;
 end if;
 select nullif(btrim(full_name),'') into actor from public.profiles where id=auth.uid();
 insert into public.pond_activity_events(event_key,transaction_id,source_table,source_id,
  farm_id,pond_id,related_pond_id,pond_name,related_pond_name,crop_id,activity_type,category,
  actor_name,before_value,after_value,financial_only)
 values(key,txid_current(),tg_table_name,src,p.farm_id,p.id,related,p.name,related_name,
  coalesce(nullif(r->>'crop_id',''),nullif(r->>'source_crop_id',''))::uuid,kind,
  coalesce(a,b)->>'category',coalesce(actor,case when auth.uid() is null then 'System' else 'Name not recorded' end),
  b,a,tg_table_name='manual_expenses');
 return null;
end $function$
;
CREATE OR REPLACE FUNCTION public.validate_farm_timezone()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
begin
  if not exists(select 1 from pg_catalog.pg_timezone_names where name=new.timezone) then
    raise exception 'Choose a valid farm timezone' using errcode='22023';
  end if;
  return new;
end $function$
;
CREATE OR REPLACE FUNCTION public.can_write_pond(p_pond uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select public.has_app_data_access() and (select exists(
    select 1 from public.ponds p join public.farms f on f.id=p.farm_id
    where p.id=p_pond and f.archived_at is null and (f.owner_user_id=auth.uid() or exists(
      select 1 from public.farm_members fm left join public.farm_member_pond_access a on a.farm_member_id=fm.id
      where fm.farm_id=f.id and fm.user_id=auth.uid() and fm.status='ACTIVE' and fm.role in ('MANAGER','WORKER')
        and ((fm.default_permission_level='WRITE' and not exists(select 1 from public.farm_member_pond_access a2 where a2.farm_member_id=fm.id)) or (a.pond_id=p.id and a.permission_level='WRITE'))
    ))
  ));
$function$
;
CREATE OR REPLACE FUNCTION public.is_farm_member(p_farm uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select public.has_app_data_access() and (select exists(select 1 from public.farms f where f.id=p_farm and f.owner_user_id=auth.uid() and f.archived_at is null)
  or exists(select 1 from public.farm_members fm where fm.farm_id=p_farm and fm.user_id=auth.uid() and fm.status='ACTIVE' and exists(select 1 from public.farms f where f.id=fm.farm_id and f.archived_at is null)));
$function$
;
CREATE OR REPLACE FUNCTION public.can_access_pond(p_pond uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select public.has_app_data_access() and (select exists(
    select 1 from public.ponds p join public.farms f on f.id=p.farm_id
    where p.id=p_pond and f.archived_at is null and (f.owner_user_id=auth.uid() or exists(
      select 1 from public.farm_members fm left join public.farm_member_pond_access a on a.farm_member_id=fm.id
      where fm.farm_id=f.id and fm.user_id=auth.uid() and fm.status='ACTIVE'
        and (not exists(select 1 from public.farm_member_pond_access a2 where a2.farm_member_id=fm.id) or a.pond_id=p.id)
    ))
  ));
$function$
;
CREATE OR REPLACE FUNCTION public.guard_reset_workspace_write()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare row_data jsonb; farm uuid; pond uuid; product uuid;
begin
 row_data:=case when tg_op='DELETE' then to_jsonb(old) else to_jsonb(new) end;
 if public.farm_reset_deleting(row_data) then
  if tg_op='DELETE' then return old; else return new; end if;
 end if;
 farm:=(row_data->>'farm_id')::uuid;
 pond:=(row_data->>'pond_id')::uuid;
 product:=(row_data->>'product_id')::uuid;
 if farm is null and pond is not null then select farm_id into farm from public.ponds where id=pond; end if;
 if farm is null and product is not null then select farm_id into farm from public.inventory_products where id=product; end if;
 -- Root creation must not appear after reset has collected its pond/product
 -- IDs. SHARE blocks behind reset's NO KEY UPDATE; child writers keep their
 -- existing pond/product locks and never acquire a conflicting farm lock.
 if tg_table_name in ('ponds','inventory_products') and tg_op<>'DELETE' then
  if tg_op='INSERT' or (to_jsonb(old)->>'farm_id') is distinct from (row_data->>'farm_id') then
   perform 1 from public.farms where id=farm for share;
   if not found then
    raise exception 'This farm workspace was reset. Refresh and reopen the current farm.' using errcode='22023';
   end if;
  end if;
 end if;
 if exists(select 1 from public.farms where id=farm and archived_at is not null)
  or exists(select 1 from public.farm_reset_requests where previous_farm_id=farm) then
  raise exception 'This farm workspace was reset. Refresh and reopen the current farm.' using errcode='22023';
 end if;
 if tg_op='DELETE' then return old; else return new; end if;
end $function$
;
CREATE OR REPLACE FUNCTION public.validate_farm_pond_assignment()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if not exists(select 1 from public.farm_members m join public.ponds p
      on p.farm_id=m.farm_id where m.id=new.farm_member_id and p.id=new.pond_id) then
    raise exception 'Assigned ponds must belong to the member farm' using errcode='23514';
  end if;
  return new;
end $function$
;
CREATE OR REPLACE FUNCTION public.close_pond_cycle(p_pond_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare p public.ponds; c public.pond_crop_cycles;
begin
  if not public.has_app_data_access() then raise exception 'Active farm access required' using errcode='42501'; end if;
  select * into p from public.ponds where id=p_pond_id for update;
  if not found or not exists(select 1 from public.farms where id=p.farm_id and owner_user_id=auth.uid() and archived_at is null) then
    raise exception 'Only the farm owner can close this cycle' using errcode='42501'; end if;
  if p.status='CLOSED' then return; end if;
  if exists(select 1 from public.buyer_deals where pond_id=p.id and status in ('REQUESTED','CONFIRMED','HARVESTING','RECONCILIATION','DISPUTED')) then
    raise exception 'Complete or withdraw the active buyer deal before closing this cycle'; end if;
  select * into c from public.pond_crop_cycles where pond_id=p.id and closed_at is null for update;
  if not found then raise exception 'This pond has no active cycle'; end if;
  update public.pond_crop_cycles set closed_at=now() where id=c.id;
  update public.ponds set status='CLOSED',closed_at=now() where id=p.id;
  insert into public.audit_logs(actor_user_id,action,entity_type,entity_id,after_json)
    values(auth.uid(),'CYCLE_CLOSED','pond_crop_cycle',c.id,jsonb_build_object('pond_id',p.id));
end $function$
;
CREATE OR REPLACE FUNCTION public.guard_store_purchase_usage_date()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_day date; v_purchase date; v_product uuid;
begin
 if tg_table_name='inventory_allocations' then
  if tg_op='UPDATE' and new.receipt_id=old.receipt_id and new.usage_id=old.usage_id
    and new.quantity<=old.quantity then return new; end if;
  select activity_date,product_id into v_day,v_product from public.inventory_usage where id=new.usage_id;
  perform 1 from public.inventory_products where id=v_product for update;
  perform 1 from public.inventory_receipts where id=new.receipt_id for update;
  v_purchase:=public.store_receipt_purchase_date(new.receipt_id);
  if v_purchase is null or v_day<v_purchase then
   raise exception 'Store stock cannot be used before its purchase date. Choose a later usage date or correct the Store purchase date.' using errcode='22023';
  end if;
 elsif tg_table_name='inventory_usage' then
  if new.activity_date is not distinct from old.activity_date then return new; end if;
  perform 1 from public.inventory_products where id=new.product_id for update;
  if exists(select 1 from public.inventory_allocations a where a.usage_id=new.id
    and new.activity_date<public.store_receipt_purchase_date(a.receipt_id)) then
   raise exception 'Store stock cannot be used before its purchase date. Save the date correction through the pond records form to reallocate eligible stock.' using errcode='22023';
  end if;
 elsif tg_table_name='inventory_receipts' then
  if (new.record_date,new.received_at) is not distinct from (old.record_date,old.received_at) then return new; end if;
  select coalesce(new.record_date,(new.received_at at time zone coalesce(f.timezone,'Asia/Kolkata'))::date)
    into v_purchase from public.inventory_products p join public.farms f on f.id=p.farm_id where p.id=new.product_id;
  perform 1 from public.inventory_products where id=new.product_id for update;
  if exists(select 1 from public.inventory_allocations a join public.inventory_usage u on u.id=a.usage_id
    where a.receipt_id=new.id and u.activity_date<v_purchase) then
   raise exception 'The purchase date cannot be later than pond usage supplied by this purchase. Correct the usage date first.' using errcode='22023';
  end if;
 end if;
 return new;
end $function$
;
CREATE OR REPLACE FUNCTION public.prevent_duplicate_pond_identity()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if tg_op = 'UPDATE' then
    if new.farm_id = old.farm_id
       and lower(btrim(new.name)) is not distinct from lower(btrim(old.name)) then
      return new;
    end if;
  end if;
  if nullif(btrim(new.name), '') is null then
    raise exception 'Enter a pond name' using errcode = '22023';
  end if;
  perform pg_advisory_xact_lock(
    hashtextextended(new.farm_id::text || ':' || lower(btrim(new.name)), 0)
  );
  if exists (
    select 1 from public.ponds p
    where p.farm_id = new.farm_id and p.id <> new.id
      and lower(btrim(p.name)) = lower(btrim(new.name))
  ) then
    raise exception 'A pond with this name already exists in this farm. Use the existing pond or choose a different name.'
      using errcode = '23505', constraint = 'ponds_persistent_farm_name_key';
  end if;
  return new;
end $function$
;
CREATE OR REPLACE FUNCTION public.start_quick_cycle(p_pond_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare p public.ponds;
begin
  if not public.has_app_data_access() then raise exception 'Active farm access required' using errcode='42501'; end if;
  select * into p from public.ponds where id=p_pond_id for update;
  if not found or not exists(select 1 from public.farms f where f.id=p.farm_id and f.owner_user_id=auth.uid() and f.archived_at is null) then
    raise exception 'Only the farm owner can start this cycle' using errcode='42501';
  end if;
  if p.status <> 'ACTIVE' then raise exception 'This pond is closed'; end if;
  -- Retrying after a successful start is harmless.
  if exists(select 1 from public.pond_seed_stockings where request_key=p.id and pond_id=p.id) then return; end if;
  if p.planned_total_seed is null or p.planned_stocking_date is null or
      nullif(trim(p.hatchery_name),'') is null or p.check_tray_count < 1 then
    raise exception 'Complete the pond setup before starting a cycle';
  end if;
  -- The user supplies a combined seed total. No purchase or bonus split is
  -- inferred, and entering a hatchery name does not imply verified provenance.
  perform public.record_pond_stocking(p.id,null,p.hatchery_name,p.species,
    p.planned_total_seed,0,p.planned_stocking_date,p.id);
end $function$
;
CREATE OR REPLACE FUNCTION public.set_pond_application_recorded_at()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  new.application_date := now();
  return new;
end;
$function$
;
CREATE OR REPLACE FUNCTION public.can_view_pond_financials(p_pond uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select public.can_access_pond(p_pond) and (select exists(select 1 from public.ponds p join public.farms f on f.id=p.farm_id where p.id=p_pond and f.owner_user_id=auth.uid())
  or exists(select 1 from public.ponds p join public.farm_members fm on fm.farm_id=p.farm_id where p.id=p_pond and fm.user_id=auth.uid() and fm.status='ACTIVE' and fm.can_view_financials=true));
$function$
;
CREATE OR REPLACE FUNCTION public.recalculate_pond_metrics(p_pond uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if not public.can_write_pond(p_pond) then
    raise exception 'Not authorized for this pond' using errcode='42501'; end if;
  perform 1 from public.ponds where id=p_pond and status='ACTIVE' for update;
  if not found then raise exception 'Choose an active pond' using errcode='22023'; end if;
  perform public.refresh_feed_derived_biomass(p_pond);
  return (select to_jsonb(m) from public.get_pond_operational_metrics(p_pond) m);
end $function$
;
CREATE OR REPLACE FUNCTION public.claim_farm_invitation(p_invite_code text)
 RETURNS farm_members
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_i public.farm_invitations; v_p public.profiles; v_m public.farm_members; v_pond uuid; v_verified_phone text;
begin
  if not public.has_app_data_access() then raise exception 'Technicians cannot join farms' using errcode='42501'; end if;
  select * into v_p from public.profiles where id=auth.uid();
  select * into v_i from public.farm_invitations where invite_code=lower(trim(p_invite_code)) for update;
  if not found or v_i.status<>'PENDING' then raise exception 'Invitation is invalid or no longer active'; end if;
  if v_i.expires_at<now() then update public.farm_invitations set status='EXPIRED' where id=v_i.id; raise exception 'Invitation has expired'; end if;
  select phone into v_verified_phone from auth.users
    where id=auth.uid() and phone_confirmed_at is not null;
  if v_verified_phone is null or
      regexp_replace(v_verified_phone,'[^0-9]','','g') is distinct from
      regexp_replace(v_i.mobile,'[^0-9]','','g') then raise exception 'Sign in with the mobile number that received this invitation' using errcode='42501'; end if;
  if not exists(select 1 from public.farms where id=v_i.farm_id and archived_at is null)
      or exists(select 1 from unnest(v_i.pond_ids) id where not exists(
        select 1 from public.ponds p where p.id=id and p.farm_id=v_i.farm_id)) then
    raise exception 'Invitation no longer matches an active farm' using errcode='42501';
  end if;
  insert into public.farm_members(farm_id,user_id,role,can_view_financials,can_view_market,default_permission_level,status,invited_by,joined_at)
  values(v_i.farm_id,auth.uid(),v_i.role,v_i.can_view_financials,v_i.can_view_market,v_i.permission_level,'ACTIVE',v_i.invited_by,now())
  on conflict(farm_id,user_id) do update set role=excluded.role,can_view_financials=excluded.can_view_financials,can_view_market=excluded.can_view_market,default_permission_level=excluded.default_permission_level,status='ACTIVE',joined_at=now()
  returning * into v_m;
  delete from public.farm_member_pond_access where farm_member_id=v_m.id;
  if cardinality(v_i.pond_ids)>0 then
    foreach v_pond in array v_i.pond_ids loop
      insert into public.farm_member_pond_access(farm_member_id,pond_id,permission_level) values(v_m.id,v_pond,v_i.permission_level)
      on conflict(farm_member_id,pond_id) do update set permission_level=excluded.permission_level;
    end loop;
  end if;
  update public.farm_invitations set status='CLAIMED',claimed_by=auth.uid(),claimed_at=now() where id=v_i.id;
  insert into public.audit_logs(actor_user_id,action,entity_type,entity_id,after_json) values(auth.uid(),'FARM_INVITATION_CLAIMED','farm_member',v_m.id,to_jsonb(v_m));
  return v_m;
end $function$
;
CREATE OR REPLACE FUNCTION public.store_receipt_purchase_date(p_receipt uuid)
 RETURNS date
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 select coalesce(r.record_date,(r.received_at at time zone coalesce(f.timezone,'Asia/Kolkata'))::date)
 from public.inventory_receipts r join public.inventory_products p on p.id=r.product_id
 join public.farms f on f.id=p.farm_id where r.id=p_receipt
$function$
;
CREATE OR REPLACE FUNCTION public.redate_inventory_usage(p_usage uuid, p_day date)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare u public.inventory_usage; a record; v_released numeric:=0;
begin
 select * into strict u from public.inventory_usage where id=p_usage for update;
 if p_day is not distinct from u.activity_date then return; end if;
 perform 1 from public.inventory_products where id=u.product_id for update;
 if public.store_activity_is_protected(u.crop_id,u.activity_date)
    or public.store_activity_is_protected(u.crop_id,p_day) then
  raise exception 'This usage is in a closed cycle or dated on/before an outgoing nursery transfer and is protected. Choose a later date for ongoing usage.' using errcode='22023';
 end if;
 for a in select x.* from public.inventory_allocations x
   where x.usage_id=u.id and public.store_receipt_purchase_date(x.receipt_id)>p_day
   order by x.receipt_id,x.id for update loop
  update public.inventory_receipts set remaining=remaining+a.quantity where id=a.receipt_id;
  delete from public.inventory_allocations where id=a.id;
  v_released:=v_released+a.quantity;
 end loop;
 update public.inventory_usage set activity_date=p_day,quantity=quantity-v_released,
   cost=(select round(coalesce(sum(quantity*unit_cost),0),2) from public.inventory_allocations where usage_id=u.id)
   where id=u.id;
end $function$
;
CREATE OR REPLACE FUNCTION public.resize_inventory_usage(p_usage uuid, p_quantity numeric)
 RETURNS numeric
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare u public.inventory_usage; a record; r record; delta numeric; take numeric; v_cost numeric;
begin
 select * into strict u from public.inventory_usage where id=p_usage for update;
 perform 1 from public.inventory_products where id=u.product_id for update;
 delta:=p_quantity-u.quantity;
 if delta<>0 and public.store_activity_is_protected(u.crop_id,u.activity_date) then
  raise exception 'This usage is in a closed cycle or dated on/before an outgoing nursery transfer and is protected. Choose a later date for ongoing usage.' using errcode='22023';
 end if;
 if delta>0 then
  if delta>(select coalesce(sum(remaining),0) from public.inventory_receipts
    where product_id=u.product_id and usage_blocked_at is null) then
   raise exception 'Not enough stock. Reduce the quantity or add stock first.' using errcode='22023';
  end if;
  if delta>(select coalesce(sum(remaining),0) from public.inventory_receipts
    where product_id=u.product_id and usage_blocked_at is null
      and public.store_receipt_purchase_date(id)<=u.activity_date) then
   raise exception 'Not enough Store stock purchased on or before the usage date. Choose a later date, add eligible stock, unblock a purchase, or reduce the quantity.' using errcode='22023';
  end if;
  for r in select * from public.inventory_receipts where product_id=u.product_id and remaining>0
    and usage_blocked_at is null and public.store_receipt_purchase_date(id)<=u.activity_date
    order by received_at,fifo_sequence,id for update loop
   take:=least(delta,r.remaining);
   insert into public.inventory_allocations(usage_id,receipt_id,quantity,unit_cost)
    values(u.id,r.id,take,coalesce(r.frozen_unit_cost,r.total_cost/r.quantity));
   update public.inventory_receipts set remaining=remaining-take where id=r.id;
   delta:=delta-take; exit when delta=0;
  end loop;
 elsif delta<0 then
  delta:=-delta;
  for a in select * from public.inventory_allocations where usage_id=u.id order by id desc for update loop
   take:=least(delta,a.quantity);
   update public.inventory_receipts set remaining=remaining+take where id=a.receipt_id;
   if take=a.quantity then delete from public.inventory_allocations where id=a.id;
   else update public.inventory_allocations set quantity=quantity-take where id=a.id; end if;
   delta:=delta-take; exit when delta=0;
  end loop;
 end if;
 select round(coalesce(sum(quantity*unit_cost),0),2) into v_cost from public.inventory_allocations where usage_id=u.id;
 update public.inventory_usage set quantity=p_quantity,cost=v_cost,entered_by=auth.uid() where id=u.id;
 return v_cost;
end $function$
;
CREATE OR REPLACE FUNCTION public.reset_farm_data(p_request uuid, p_farm uuid, p_confirmation text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare f public.farms; old_request public.farm_reset_requests; next_id uuid;
 new_farm uuid:=gen_random_uuid(); farm_ids uuid[]; pond_ids uuid[]; crop_ids uuid[]; product_ids uuid[];
 block_keys text[]; seed_ids uuid[]; feed_ids uuid[]; entity_count integer; entities uuid[]; deleted jsonb; target record;
 inventory_setting text:=coalesce(current_setting('aqualedger.inventory_write',true),'');
 inline_setting text:=coalesce(current_setting('aqualedger.inline_record_write',true),'');
begin
 if not public.has_app_data_access() then raise exception 'Active farm access required.' using errcode='42501'; end if;
 if p_request is null then raise exception 'Choose a reset request.' using errcode='22023'; end if;
 -- Serialize this owner's resets without blocking FK checks from an in-flight
 -- pond report/preparation writer while reset waits for that writer's pond.
 perform 1 from public.profiles where id=auth.uid() for no key update;
 select * into old_request from public.farm_reset_requests where id=p_request;
 if found then
  if old_request.previous_farm_id is distinct from p_farm or old_request.entered_by is distinct from auth.uid()
   or old_request.confirmation is distinct from p_confirmation then
   raise exception 'This reset request was already used with different details.' using errcode='22023';
  end if;
  next_id:=old_request.new_farm_id;
  -- A retry after another reset must return the current surviving workspace.
  loop
   select new_farm_id into new_farm from public.farm_reset_requests
    where previous_farm_id=next_id and entered_by=auth.uid() order by created_at desc limit 1;
   exit when not found;
   next_id:=new_farm;
  end loop;
  return next_id;
 end if;
 -- Activity inserts check their farm FK after locking their pond. KEY SHARE
 -- from that check must coexist while reset waits for the pond writer.
 select * into f from public.farms where id=p_farm for no key update;
 if f.id is null or f.owner_user_id<>auth.uid() or f.archived_at is not null then
  raise exception 'Only the farm owner can reset an active farm. Refresh your farm list.' using errcode='42501';
 end if;
 if p_confirmation is distinct from f.name then raise exception 'Type the farm name exactly to confirm the reset.' using errcode='22023'; end if;
 -- Include only proven reset ancestors, never independent farms with the same name.
 with recursive lineage(id) as (
  select f.id union select r.previous_farm_id from public.farm_reset_requests r join lineage l on r.new_farm_id=l.id where r.entered_by=auth.uid()
 ) select coalesce(array_agg(a.id),'{}') into farm_ids from public.farms a join lineage l on l.id=a.id where a.owner_user_id=auth.uid();
 perform id from public.farms where id=any(farm_ids) order by id for no key update;
 perform id from public.ponds where farm_id=any(farm_ids) order by id for update;
 perform id from public.inventory_products where farm_id=any(farm_ids) order by id for update;
 select coalesce(array_agg(id),'{}') into pond_ids from public.ponds where farm_id=any(farm_ids);
 select coalesce(array_agg(id),'{}') into crop_ids from public.pond_crop_cycles where pond_id=any(pond_ids);
 select coalesce(array_agg(id),'{}') into product_ids from public.inventory_products where farm_id=any(farm_ids);
 select coalesce(array_agg(distinct user_id::text||':'||block_id::text),'{}') into block_keys from public.pond_block_members where pond_id=any(pond_ids);
 select coalesce(array_agg(s.id),'{}') into seed_ids from public.seed_agreements s where s.farm_id=any(farm_ids) or
  (s.farm_id is null and s.farmer_user_id=auth.uid() and
   (exists(select 1 from public.seed_pond_allocations a where a.seed_agreement_id=s.id and a.pond_id=any(pond_ids)) or
    exists(select 1 from public.pond_seed_stockings a where a.seed_agreement_id=s.id and a.pond_id=any(pond_ids))) and
   not exists(select 1 from public.seed_pond_allocations a where a.seed_agreement_id=s.id and not a.pond_id=any(pond_ids)) and
   not exists(select 1 from public.pond_seed_stockings a where a.seed_agreement_id=s.id and not a.pond_id=any(pond_ids)));
 select coalesce(array_agg(distinct feed_product_id),'{}') into feed_ids
  from public.farm_feed_catalog_links where farm_id=any(farm_ids);
 perform id from public.feed_products where id=any(feed_ids) order by id for update;
 entities:=farm_ids||pond_ids||crop_ids||product_ids;
 -- Durable provenance includes records removed before this reset, even when
 -- their audit messages contain no snapshots. Composite request keys count too.
 select array(select distinct id from (
  select unnest(entities) id
  union select entity_id from public.farm_record_origins where farm_id=any(farm_ids)
  union select entry_id from public.store_purchase_deletions where farm_id=any(farm_ids)
  union select request_id from public.store_purchase_deletions where farm_id=any(farm_ids)
 ) ids) into entities;
 -- Upgrade older snapshots through explicit references, never free-text matches.
 loop
  entity_count:=cardinality(entities);
  select array(select distinct id from (
   select unnest(entities) id
   union select a.entity_id from public.audit_logs a where a.entity_id is not null and (
    public.farm_reset_json_references(a.before_json,entities) or
    public.farm_reset_json_references(a.after_json,entities))
  ) ids) into entities;
  exit when cardinality(entities)=entity_count;
 end loop;
 -- Reject invalid cross-farm references rather than deleting another farm's stock or setup.
 if exists(select 1 from public.inventory_usage where
   (pond_id=any(pond_ids)) is distinct from (product_id=any(product_ids)))
  or exists(select 1 from public.pond_nursery_transfers where
   (source_pond_id=any(pond_ids)) is distinct from (destination_pond_id=any(pond_ids)))
  or exists(select 1 from public.seed_pond_allocations a join public.seed_agreements s on s.id=a.seed_agreement_id
   where s.farm_id is not null and (a.pond_id=any(pond_ids)) is distinct from (s.farm_id=any(farm_ids))) then
  raise exception 'This farm has inconsistent links to another farm. Contact support before resetting.' using errcode='22023';
 end if;
 insert into public.farm_reset_deletion_scope select txid_current(),id,auth.uid() from unnest(farm_ids) id;
 perform set_config('aqualedger.inventory_write','yes',true);
 perform set_config('aqualedger.inline_record_write','yes',true);
 -- Ordered child-first deletion keeps all normal history/ledger protections enabled.
 for target in select * from (values
  ('pond_cycle_record_links','crop_id=any($3)'),
  ('pond_cycle_shares','crop_id=any($3)'),
  ('harvest_awards','opportunity_id in(select id from public.harvest_opportunities where pond_id=any($2))'),
  ('harvest_messages','invite_id in(select id from public.harvest_invites where opportunity_id in(select id from public.harvest_opportunities where pond_id=any($2)))'),
  ('harvest_invites','opportunity_id in(select id from public.harvest_opportunities where pond_id=any($2))'),
  ('harvest_opportunities','pond_id=any($2)'),
  ('harvest_finalizations','harvest_id in(select id from public.harvests where pond_id=any($2))'),
  ('harvest_submissions','harvest_id in(select id from public.harvests where pond_id=any($2))'),
  ('harvests','pond_id=any($2)'),
  ('buyer_deals','pond_id=any($2)'),
  ('seed_pond_allocations','pond_id=any($2)'),
  ('pond_seed_stockings','pond_id=any($2)'),
  ('pond_nursery_transfer_allocations','source_pond_id=any($2) or destination_pond_id=any($2)'),
  ('pond_nursery_transfers','source_pond_id=any($2) or destination_pond_id=any($2)'),
  ('inventory_allocations','receipt_id in(select id from public.inventory_receipts where product_id=any($4))'),
  ('inventory_removal_allocations','receipt_id in(select id from public.inventory_receipts where product_id=any($4))'),
  ('inventory_usage','product_id=any($4)'),
  ('inventory_removals','product_id=any($4)'),
  ('inventory_receipts','product_id=any($4)'),
  ('inventory_stock_totals','product_id=any($4)'),
  ('pond_feed_entries','pond_id=any($2)'),
  ('pond_application_entries','pond_id=any($2)'),
  ('pond_feed_day_details','pond_id=any($2)'),
  ('manual_expenses','pond_id=any($2)'),
  ('count_samples','pond_id=any($2)'),
  ('pond_metric_snapshots','pond_id=any($2)'),
  ('pond_growth_observations','pond_id=any($2)'),
  ('pond_tray_checks','pond_id=any($2)'),
  ('pond_water_reports','pond_id=any($2)'),
  ('pond_vibrio_reports','pond_id=any($2)'),
  ('pond_harvest_records','pond_id=any($2)'),
  ('store_pl_removal_requests','store_pl_record_id in(select id from public.store_pl_records where farm_id=any($1))'),
  ('store_pl_cost_movements','farm_id=any($1)'),
  ('store_pl_records','farm_id=any($1)'),
  ('pond_cycle_edit_requests','pond_id=any($2)'),
  ('pond_cycle_counters','pond_id=any($2)'),
  ('pond_crop_cycles','pond_id=any($2)'),
  ('seed_agreements','id=any($5)'),
  ('inventory_products','farm_id=any($1)'),
  ('application_catalog_items','farm_id=any($1)'),
  ('store_entry_edit_requests','farm_id=any($1)'),
  ('store_lifecycle_requests','farm_id=any($1)'),
  ('store_purchase_deletions','farm_id=any($1)'),
  ('store_activity_events','farm_id=any($1)'),
  ('farmer_report_selections','farm_id=any($1)'),
  ('farm_invitations','farm_id=any($1)'),
  ('farm_member_pond_access','pond_id=any($2) or farm_member_id in(select id from public.farm_members where farm_id=any($1))'),
  ('farm_members','farm_id=any($1)'),
  ('pond_stars','pond_id=any($2)'),
  ('pond_block_members','pond_id=any($2)'),
  ('ponds','farm_id=any($1)')
 ) as targets(table_name,predicate) loop
  for deleted in execute format('delete from public.%I as removed where %s returning to_jsonb(removed)',target.table_name,target.predicate)
   using farm_ids,pond_ids,crop_ids,product_ids,seed_ids loop
   if deleted->>'id' ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then entities:=array_append(entities,(deleted->>'id')::uuid); end if;
  end loop;
 end loop;
 delete from public.pond_blocks b where (b.user_id::text||':'||b.id::text)=any(block_keys) and not exists(select 1 from public.pond_block_members m where m.user_id=b.user_id and m.block_id=b.id);
 delete from public.reviews where source_transaction_id=any(entities) or subject_id=any(entities);
 delete from public.notifications where entity_id=any(entities);
 delete from public.audit_logs where entity_id=any(entities);
 -- The single retained shell carries only its name; setup uses new-farm defaults.
 insert into public.farms(id,owner_user_id,name) values(new_farm,f.owner_user_id,f.name);
 insert into public.farm_reset_requests(id,previous_farm_id,new_farm_id,entered_by,confirmation,cleanup_farm_ids,cleanup_pond_ids)
  values(p_request,f.id,new_farm,auth.uid(),p_confirmation,farm_ids,pond_ids);
 delete from public.store_activity_events where farm_id=new_farm;
 -- Activity also includes ponds/records deleted before this reset. Scope by
 -- farm, after all business deletions, while the protected reset scope is live.
 delete from public.pond_activity_events where farm_id=any(farm_ids);
 delete from public.farms where id=any(farm_ids);
 -- Shared/built-in catalog options survive; private definitions are forgotten
 -- only after the last farm and historical reference have gone.
 delete from public.feed_products catalog where catalog.id=any(feed_ids) and not catalog.platform_managed
  and not exists(select 1 from public.farm_feed_catalog_links l where l.feed_product_id=catalog.id)
  and not exists(select 1 from public.inventory_products p where p.feed_product_id=catalog.id)
  and not exists(select 1 from public.pond_feed_entries e where e.feed_product_id=catalog.id)
  and not exists(select 1 from public.feed_prices p where p.feed_product_id=catalog.id);
 delete from public.farm_reset_deletion_scope where transaction_id=txid_current() and actor_id=auth.uid();
 perform set_config('aqualedger.inventory_write',inventory_setting,true);
 perform set_config('aqualedger.inline_record_write',inline_setting,true);
 return new_farm;
end $function$
;
CREATE OR REPLACE FUNCTION public.save_farmer_report_selection_with_filters(p_farm uuid, p_name text, p_cycle_ids uuid[], p_filters jsonb, p_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_saved jsonb;
  v_row public.farmer_report_selections;
  v_key text;
  v_date date;
begin
  if jsonb_typeof(p_filters) is distinct from 'object' or octet_length(p_filters::text) > 131072 then
    raise exception 'Invalid report filters.' using errcode = '22023';
  end if;
  foreach v_key in array array['blocks','ponds'] loop
    if jsonb_typeof(p_filters->v_key) is distinct from 'array' then
      raise exception 'Invalid report filter choices.' using errcode = '22023';
    end if;
    if exists(select 1 from jsonb_array_elements(p_filters->v_key) item where jsonb_typeof(item) <> 'string') then
      raise exception 'Invalid report filter choices.' using errcode = '22023';
    end if;
  end loop;
  foreach v_key in array array['from','to'] loop
    if coalesce(p_filters->v_key, 'null'::jsonb) <> 'null'::jsonb then
      if jsonb_typeof(p_filters->v_key) <> 'string' or (p_filters->>v_key) !~ '^\d{4}-\d{2}-\d{2}$' then
        raise exception 'Invalid report filter date.' using errcode = '22023';
      end if;
      begin v_date := (p_filters->>v_key)::date;
      exception when invalid_datetime_format or datetime_field_overflow then
        raise exception 'Invalid report filter date.' using errcode = '22023';
      end;
    end if;
  end loop;
  if (p_filters->>'from')::date > (p_filters->>'to')::date then
    raise exception 'The From date must be on or before the To date.' using errcode = '22023';
  end if;
  if jsonb_typeof(p_filters->'search') is distinct from 'string' or char_length(p_filters->>'search') > 1000 then
    raise exception 'Invalid report search.' using errcode = '22023';
  end if;
  -- The existing function checks farm membership, ownership and cycle access.
  -- Its row lock remains held while the same transaction writes the filters.
  v_saved := public.save_farmer_report_selection(p_farm, p_name, p_cycle_ids, p_id);
  update public.farmer_report_selections set filters = p_filters
    where id = (v_saved->>'id')::uuid and farm_id = p_farm and owner_user_id = auth.uid()
    returning * into v_row;
  return to_jsonb(v_row);
end $function$
;
CREATE OR REPLACE FUNCTION public.record_pond_stocking(p_pond_id uuid, p_agreement_id uuid, p_supplier text, p_species species, p_purchased bigint, p_bonus bigint, p_stocking_date date, p_request_key uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare p public.ponds; a public.seed_agreements; c public.pond_crop_cycles; s public.pond_seed_stockings;
  used_p bigint; used_b bigint; v_id uuid; v_supplier text; v_today date;
begin
  if not public.has_app_data_access() then raise exception 'Active farm access required' using errcode='42501'; end if;
  -- All stock mutations serialize on the pond; purchase lock also prevents cross-pond overspending.
  select * into p from public.ponds where id=p_pond_id for update;
  if not found or not exists(select 1 from public.farms where id=p.farm_id and owner_user_id=auth.uid() and archived_at is null) then
    raise exception 'Only the farm owner can stock this pond' using errcode='42501'; end if;
  select (now() at time zone timezone)::date into v_today from public.farms where id=p.farm_id;
  if p.status<>'ACTIVE' or p_request_key is null or p_species is null or p_purchased is null or p_bonus is null
    or p_purchased<0 or p_bonus<0 or p_purchased>1000000000 or p_bonus>1000000000 or p_purchased+p_bonus<=0
    or p_stocking_date is null or p_stocking_date>v_today or p_stocking_date<'2015-01-01'::date then raise exception 'Check stocking quantities and date'; end if;
  perform pg_advisory_xact_lock(hashtextextended(p_request_key::text,0));
  select * into s from public.pond_seed_stockings where request_key=p_request_key;
  if found then
    if s.pond_id<>p_pond_id or s.entered_by<>auth.uid() or s.seed_agreement_id is distinct from p_agreement_id or s.purchased_pl<>p_purchased
      or s.bonus_pl<>p_bonus or s.stocking_date<>p_stocking_date or (p_agreement_id is null and s.supplier_name<>coalesce(nullif(trim(p_supplier),''),'Other supplier'))
      or not exists(select 1 from public.pond_crop_cycles where id=s.crop_id and species=p_species) then raise exception 'Request already used with different details'; end if;
    return s.id;
  end if;
  if p_agreement_id is not null then
    select * into a from public.seed_agreements where id=p_agreement_id for update;
    if not found or a.farmer_user_id<>auth.uid() or a.farm_id is distinct from p.farm_id or a.status<>'CONFIRMED' then
      raise exception 'Choose a confirmed purchase for this farm'; end if;
    if a.species<>p_species or p_stocking_date<a.purchase_date then raise exception 'Species or stocking date does not match the purchase'; end if;
    if exists(select 1 from public.seed_pond_allocations where seed_agreement_id=a.id) then raise exception 'This older purchase needs allocation reconciliation before further stocking'; end if;
    select coalesce(sum(purchased_pl),0),coalesce(sum(bonus_pl),0) into used_p,used_b from public.pond_seed_stockings where seed_agreement_id=a.id;
    if used_p+p_purchased>a.purchased_seed or used_b+p_bonus>a.bonus_seed then raise exception 'Stocking exceeds the remaining purchased or bonus PL'; end if;
    select company_name into v_supplier from public.hatchery_profiles where id=a.hatchery_id;
  else
    v_supplier:=coalesce(nullif(trim(p_supplier),''),'Other supplier');
    if length(v_supplier)>120 then raise exception 'Supplier name is too long'; end if;
  end if;
  select * into c from public.pond_crop_cycles where pond_id=p.id and closed_at is null;
  if found then
    if c.species<>p_species then raise exception 'Species must match the current crop'; end if;
    if p_stocking_date<c.stocking_date then raise exception 'Stocking cannot predate the current crop'; end if;
  else
    insert into public.pond_crop_cycles(pond_id,species,stocking_date) values(p.id,p_species,p_stocking_date) returning * into c;
  end if;
  insert into public.pond_seed_stockings(crop_id,pond_id,pond_name_snapshot,seed_agreement_id,source_kind,supplier_name,purchased_pl,bonus_pl,stocking_date,entered_by,request_key)
    values(c.id,p.id,p.name,a.id,case when a.id is null then 'EXTERNAL' else 'PARTNER' end,v_supplier,p_purchased,p_bonus,p_stocking_date,auth.uid(),p_request_key) returning id into v_id;
  update public.ponds set species=c.species,stocking_date=c.stocking_date,
    purchased_pl=(select sum(purchased_pl) from public.pond_seed_stockings where crop_id=c.id),
    bonus_pl=(select sum(bonus_pl) from public.pond_seed_stockings where crop_id=c.id) where id=p.id;
  insert into public.audit_logs(actor_user_id,action,entity_type,entity_id,after_json)
    values(auth.uid(),'POND_STOCKED','pond_seed_stocking',v_id,jsonb_build_object('pond_id',p.id,'agreement_id',a.id,'purchased_pl',p_purchased,'bonus_pl',p_bonus));
  return v_id;
end $function$
;
DO $constraint$ BEGIN
 IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid='public.count_samples'::regclass AND conname='count_samples_finite_values') THEN
  ALTER TABLE public."count_samples" ADD CONSTRAINT "count_samples_finite_values" CHECK ((count_value IS NULL OR count_value > '-Infinity'::numeric AND count_value < 'Infinity'::numeric) AND (sample_weight IS NULL OR sample_weight > '-Infinity'::numeric AND sample_weight < 'Infinity'::numeric) AND (sample_quantity IS NULL OR sample_quantity > '-Infinity'::numeric AND sample_quantity < 'Infinity'::numeric)) NOT VALID;
 END IF;
END $constraint$;
DO $constraint$ BEGIN
 IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid='public.manual_expenses'::regclass AND conname='manual_expenses_finite_values') THEN
  ALTER TABLE public."manual_expenses" ADD CONSTRAINT "manual_expenses_finite_values" CHECK (amount IS NULL OR amount > '-Infinity'::numeric AND amount < 'Infinity'::numeric) NOT VALID;
 END IF;
END $constraint$;
DO $constraint$ BEGIN
 IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid='public.pond_water_reports'::regclass AND conname='pond_water_reports_finite_values') THEN
  ALTER TABLE public."pond_water_reports" ADD CONSTRAINT "pond_water_reports_finite_values" CHECK ((ph IS NULL OR ph > '-Infinity'::numeric AND ph < 'Infinity'::numeric) AND (dissolved_oxygen IS NULL OR dissolved_oxygen > '-Infinity'::numeric AND dissolved_oxygen < 'Infinity'::numeric) AND (salinity IS NULL OR salinity > '-Infinity'::numeric AND salinity < 'Infinity'::numeric) AND (temperature IS NULL OR temperature > '-Infinity'::numeric AND temperature < 'Infinity'::numeric) AND (total_alkalinity IS NULL OR total_alkalinity > '-Infinity'::numeric AND total_alkalinity < 'Infinity'::numeric) AND (bicarbonates IS NULL OR bicarbonates > '-Infinity'::numeric AND bicarbonates < 'Infinity'::numeric) AND (calcium IS NULL OR calcium > '-Infinity'::numeric AND calcium < 'Infinity'::numeric) AND (magnesium IS NULL OR magnesium > '-Infinity'::numeric AND magnesium < 'Infinity'::numeric) AND (total_hardness IS NULL OR total_hardness > '-Infinity'::numeric AND total_hardness < 'Infinity'::numeric) AND (potassium IS NULL OR potassium > '-Infinity'::numeric AND potassium < 'Infinity'::numeric) AND (total_ammonia IS NULL OR total_ammonia > '-Infinity'::numeric AND total_ammonia < 'Infinity'::numeric) AND (nitrates IS NULL OR nitrates > '-Infinity'::numeric AND nitrates < 'Infinity'::numeric) AND (total_green_colonies IS NULL OR total_green_colonies > '-Infinity'::numeric AND total_green_colonies < 'Infinity'::numeric) AND (total_yellow_colonies IS NULL OR total_yellow_colonies > '-Infinity'::numeric AND total_yellow_colonies < 'Infinity'::numeric) AND (sodium IS NULL OR sodium > '-Infinity'::numeric AND sodium < 'Infinity'::numeric)) NOT VALID;
 END IF;
END $constraint$;
DO $constraint$ BEGIN
 IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid='public.farmer_report_selections'::regclass AND conname='farmer_report_filters_object') THEN
  ALTER TABLE public."farmer_report_selections" ADD CONSTRAINT "farmer_report_filters_object" CHECK (filters IS NULL OR jsonb_typeof(filters) = 'object'::text AND octet_length(filters::text) <= 131072);
 END IF;
END $constraint$;
DO $constraint$ BEGIN
 IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid='public.pond_vibrio_reports'::regclass AND conname='pond_vibrio_reports_finite_values') THEN
  ALTER TABLE public."pond_vibrio_reports" ADD CONSTRAINT "pond_vibrio_reports_finite_values" CHECK ((yellow_colonies IS NULL OR yellow_colonies > '-Infinity'::numeric AND yellow_colonies < 'Infinity'::numeric) AND (green_colonies IS NULL OR green_colonies > '-Infinity'::numeric AND green_colonies < 'Infinity'::numeric) AND (total_bacteria_count IS NULL OR total_bacteria_count > '-Infinity'::numeric AND total_bacteria_count < 'Infinity'::numeric)) NOT VALID;
 END IF;
END $constraint$;
DO $constraint$ BEGIN
 IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid='public.pond_harvest_records'::regclass AND conname='pond_harvest_records_finite_values') THEN
  ALTER TABLE public."pond_harvest_records" ADD CONSTRAINT "pond_harvest_records_finite_values" CHECK ((weight_kg IS NULL OR weight_kg > '-Infinity'::numeric AND weight_kg < 'Infinity'::numeric) AND (count_per_kg IS NULL OR count_per_kg > '-Infinity'::numeric AND count_per_kg < 'Infinity'::numeric) AND (price_per_kg IS NULL OR price_per_kg > '-Infinity'::numeric AND price_per_kg < 'Infinity'::numeric) AND (total_price IS NULL OR total_price > '-Infinity'::numeric AND total_price < 'Infinity'::numeric)) NOT VALID;
 END IF;
END $constraint$;
DO $constraint$ BEGIN
 IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid='public.pond_application_entries'::regclass AND conname='pond_application_entries_finite_values') THEN
  ALTER TABLE public."pond_application_entries" ADD CONSTRAINT "pond_application_entries_finite_values" CHECK ((quantity IS NULL OR quantity > '-Infinity'::numeric AND quantity < 'Infinity'::numeric) AND (amount IS NULL OR amount > '-Infinity'::numeric AND amount < 'Infinity'::numeric)) NOT VALID;
 END IF;
END $constraint$;
-- Replace only the two verified versions of this rule. Keep stock, costs,
-- receipts and product definitions intact; invalid existing data rolls back.
DO $feed_rule$
DECLARE present text;
BEGIN
 SELECT pg_get_constraintdef(oid,true) INTO present FROM pg_constraint
 WHERE conrelid='public.inventory_products'::regclass AND conname='store_feed_identity';
 IF present IS DISTINCT FROM 'CHECK (category <> ''Feed''::text OR brand IS NOT NULL AND (feed_number IS NOT NULL OR NULLIF(btrim(feed_code), ''''::text) IS NOT NULL) AND unit = ''kg''::text AND package_weight IS NOT NULL AND package_weight > 0::numeric AND package_weight <= 999999999::numeric AND package_weight = round(package_weight, 3))' AND present IS DISTINCT FROM 'CHECK (category <> ''Feed''::text OR brand IS NOT NULL AND (feed_number IS NOT NULL OR NULLIF(btrim(feed_code), ''''::text) IS NOT NULL) AND unit = ''kg''::text AND (package_weight = ANY (ARRAY[10::numeric, 15::numeric, 20::numeric, 25::numeric])))' THEN
  RAISE EXCEPTION 'Unexpected Feed bag-weight rule. No changes were made.';
 END IF;
 IF present='CHECK (category <> ''Feed''::text OR brand IS NOT NULL AND (feed_number IS NOT NULL OR NULLIF(btrim(feed_code), ''''::text) IS NOT NULL) AND unit = ''kg''::text AND (package_weight = ANY (ARRAY[10::numeric, 15::numeric, 20::numeric, 25::numeric])))' THEN
  ALTER TABLE public.inventory_products DROP CONSTRAINT store_feed_identity;
  ALTER TABLE public.inventory_products ADD CONSTRAINT store_feed_identity CHECK (category <> 'Feed'::text OR brand IS NOT NULL AND (feed_number IS NOT NULL OR NULLIF(btrim(feed_code), ''::text) IS NOT NULL) AND unit = 'kg'::text AND package_weight IS NOT NULL AND package_weight > 0::numeric AND package_weight <= 999999999::numeric AND package_weight = round(package_weight, 3));
 END IF;
END $feed_rule$;
CREATE INDEX IF NOT EXISTS ponds_farm_normalized_identity_lookup ON public.ponds USING btree (farm_id, lower(btrim(name)));
DROP TRIGGER IF EXISTS "validate_farm_timezone" ON "public"."farms";
CREATE TRIGGER validate_farm_timezone BEFORE INSERT OR UPDATE OF timezone ON public.farms FOR EACH ROW EXECUTE FUNCTION validate_farm_timezone();
DROP TRIGGER IF EXISTS "keep_record_pond" ON "public"."count_samples";
CREATE TRIGGER keep_record_pond BEFORE UPDATE ON public.count_samples FOR EACH ROW EXECUTE FUNCTION keep_record_pond();
DROP TRIGGER IF EXISTS "prevent_duplicate_pond_identity" ON "public"."ponds";
CREATE TRIGGER prevent_duplicate_pond_identity BEFORE INSERT OR UPDATE OF farm_id, name ON public.ponds FOR EACH ROW EXECUTE FUNCTION prevent_duplicate_pond_identity();
DROP TRIGGER IF EXISTS "keep_record_pond" ON "public"."pond_feed_day_details";
CREATE TRIGGER keep_record_pond BEFORE UPDATE ON public.pond_feed_day_details FOR EACH ROW EXECUTE FUNCTION keep_record_pond();
DROP TRIGGER IF EXISTS "zz_store_usage_purchase_date" ON "public"."inventory_usage";
CREATE TRIGGER zz_store_usage_purchase_date BEFORE UPDATE OF activity_date ON public.inventory_usage FOR EACH ROW EXECUTE FUNCTION guard_store_purchase_usage_date();
DROP TRIGGER IF EXISTS "zz_store_receipt_purchase_date" ON "public"."inventory_receipts";
CREATE TRIGGER zz_store_receipt_purchase_date BEFORE UPDATE OF record_date, received_at ON public.inventory_receipts FOR EACH ROW EXECUTE FUNCTION guard_store_purchase_usage_date();
DROP TRIGGER IF EXISTS "validate_farm_pond_assignment" ON "public"."farm_member_pond_access";
CREATE TRIGGER validate_farm_pond_assignment BEFORE INSERT OR UPDATE ON public.farm_member_pond_access FOR EACH ROW EXECUTE FUNCTION validate_farm_pond_assignment();
DROP TRIGGER IF EXISTS "zz_store_allocation_purchase_date" ON "public"."inventory_allocations";
CREATE TRIGGER zz_store_allocation_purchase_date BEFORE INSERT OR UPDATE ON public.inventory_allocations FOR EACH ROW EXECUTE FUNCTION guard_store_purchase_usage_date();
DROP TRIGGER IF EXISTS "require_stocking_for_application" ON "public"."pond_application_entries";
CREATE TRIGGER require_stocking_for_application BEFORE INSERT ON public.pond_application_entries FOR EACH ROW EXECUTE FUNCTION require_stocked_pond_operation();
DROP TRIGGER IF EXISTS "set_pond_application_recorded_at" ON "public"."pond_application_entries";
CREATE TRIGGER set_pond_application_recorded_at BEFORE INSERT ON public.pond_application_entries FOR EACH ROW EXECUTE FUNCTION set_pond_application_recorded_at();
-- Restore the repository's API grants, including column-only privileges.
-- Supabase's trusted service role and unrelated schemas are retained.
REVOKE ALL ON TABLE public."application_catalog_items" FROM PUBLIC,anon,authenticated;
REVOKE ALL ("active","created_at","created_by","default_unit","farm_id","id","name","normalized_name","scope","sort_order","updated_at") ON TABLE public."application_catalog_items" FROM PUBLIC,anon,authenticated;
ALTER TABLE public."application_catalog_items" ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public."audit_logs" FROM PUBLIC,anon,authenticated;
REVOKE ALL ("action","actor_user_id","after_json","before_json","created_at","entity_id","entity_type","id","request_metadata") ON TABLE public."audit_logs" FROM PUBLIC,anon,authenticated;
ALTER TABLE public."audit_logs" ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public."buyer_deals" FROM PUBLIC,anon,authenticated;
REVOKE ALL ("buyer_accepted_at","buyer_id","created_at","expected_count","farmer_accepted_at","farmer_user_id","id","indicative_price","notes","payment_type","pond_id","species","status","updated_at","withdrawn_at","withdrawn_by") ON TABLE public."buyer_deals" FROM PUBLIC,anon,authenticated;
ALTER TABLE public."buyer_deals" ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public."buyer_join_requests" FROM PUBLIC,anon,authenticated;
REVOKE ALL ("applicant_notes","applicant_user_id","buyer_name","contact_person","full_address","id","location","mobile","registration_number","review_note","reviewed_at","reviewed_by","status","submitted_at","supports_tiger","supports_vannamei","updated_at") ON TABLE public."buyer_join_requests" FROM PUBLIC,anon,authenticated;
ALTER TABLE public."buyer_join_requests" ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public."buyer_prices" FROM PUBLIC,anon,authenticated;
REVOKE ALL ("buyer_id","count_value","created_at","id","is_available","price_date","price_per_kg","published_at","remarks","species","status","updated_at") ON TABLE public."buyer_prices" FROM PUBLIC,anon,authenticated;
ALTER TABLE public."buyer_prices" ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public."buyer_profiles" FROM PUBLIC,anon,authenticated;
REVOKE ALL ("company_name","created_at","id","location","mobile","payment_type","rating","supports_tiger","supports_vannamei","updated_at","user_id","verification_status") ON TABLE public."buyer_profiles" FROM PUBLIC,anon,authenticated;
ALTER TABLE public."buyer_profiles" ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public."community_answers" FROM PUBLIC,anon,authenticated;
REVOKE ALL ("author_id","author_name","author_role","body","created_at","first_replied_at","id","parent_answer_id","question_id","removal_reason","removed_at","removed_by","request_key","revision","updated_at") ON TABLE public."community_answers" FROM PUBLIC,anon,authenticated;
ALTER TABLE public."community_answers" ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public."community_likes" FROM PUBLIC,anon,authenticated;
REVOKE ALL ("created_at","question_id","user_id") ON TABLE public."community_likes" FROM PUBLIC,anon,authenticated;
ALTER TABLE public."community_likes" ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public."community_photos" FROM PUBLIC,anon,authenticated;
REVOKE ALL ("id","object_path","question_id","sort_order") ON TABLE public."community_photos" FROM PUBLIC,anon,authenticated;
ALTER TABLE public."community_photos" ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public."community_questions" FROM PUBLIC,anon,authenticated;
REVOKE ALL ("author_id","author_name","author_role","body","created_at","first_replied_at","id","removal_reason","removed_at","removed_by","request_key","revision","title","topic","updated_at") ON TABLE public."community_questions" FROM PUBLIC,anon,authenticated;
ALTER TABLE public."community_questions" ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public."community_reports" FROM PUBLIC,anon,authenticated;
REVOKE ALL ("answer_id","created_at","details","id","question_id","reason","reporter_id","reviewed_at","reviewed_by","status") ON TABLE public."community_reports" FROM PUBLIC,anon,authenticated;
ALTER TABLE public."community_reports" ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public."community_restrictions" FROM PUBLIC,anon,authenticated;
REVOKE ALL ("blocked_at","blocked_by","reason","user_id") ON TABLE public."community_restrictions" FROM PUBLIC,anon,authenticated;
ALTER TABLE public."community_restrictions" ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public."count_samples" FROM PUBLIC,anon,authenticated;
REVOKE ALL ("average_body_weight_g","count_value","created_at","crop_id","entered_by","id","notes","pond_id","sample_date","sample_quantity","sample_weight","updated_at") ON TABLE public."count_samples" FROM PUBLIC,anon,authenticated;
ALTER TABLE public."count_samples" ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public."expert_answers" FROM PUBLIC,anon,authenticated;
REVOKE ALL ("author_id","body","created_at","id","question_id") ON TABLE public."expert_answers" FROM PUBLIC,anon,authenticated;
ALTER TABLE public."expert_answers" ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public."expert_questions" FROM PUBLIC,anon,authenticated;
REVOKE ALL ("author_id","body","created_at","id","title","topic") ON TABLE public."expert_questions" FROM PUBLIC,anon,authenticated;
ALTER TABLE public."expert_questions" ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public."farm_feed_catalog_links" FROM PUBLIC,anon,authenticated;
REVOKE ALL ("farm_id","feed_product_id") ON TABLE public."farm_feed_catalog_links" FROM PUBLIC,anon,authenticated;
ALTER TABLE public."farm_feed_catalog_links" ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public."farm_invitations" FROM PUBLIC,anon,authenticated;
REVOKE ALL ("can_view_financials","can_view_market","claimed_at","claimed_by","created_at","expires_at","farm_id","id","invite_code","invited_by","mobile","permission_level","pond_ids","role","status","updated_at") ON TABLE public."farm_invitations" FROM PUBLIC,anon,authenticated;
ALTER TABLE public."farm_invitations" ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public."farm_member_pond_access" FROM PUBLIC,anon,authenticated;
REVOKE ALL ("farm_member_id","permission_level","pond_id") ON TABLE public."farm_member_pond_access" FROM PUBLIC,anon,authenticated;
ALTER TABLE public."farm_member_pond_access" ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public."farm_members" FROM PUBLIC,anon,authenticated;
REVOKE ALL ("can_view_financials","can_view_market","created_at","default_permission_level","farm_id","id","invited_by","joined_at","role","status","updated_at","user_id") ON TABLE public."farm_members" FROM PUBLIC,anon,authenticated;
ALTER TABLE public."farm_members" ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public."farm_record_origins" FROM PUBLIC,anon,authenticated;
REVOKE ALL ("entity_id","farm_id") ON TABLE public."farm_record_origins" FROM PUBLIC,anon,authenticated;
ALTER TABLE public."farm_record_origins" ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public."farm_reset_deletion_scope" FROM PUBLIC,anon,authenticated;
REVOKE ALL ("actor_id","farm_id","transaction_id") ON TABLE public."farm_reset_deletion_scope" FROM PUBLIC,anon,authenticated;
ALTER TABLE public."farm_reset_deletion_scope" ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public."farm_reset_requests" FROM PUBLIC,anon,authenticated;
REVOKE ALL ("cleanup_farm_ids","cleanup_pond_ids","confirmation","created_at","entered_by","id","new_farm_id","previous_farm_id") ON TABLE public."farm_reset_requests" FROM PUBLIC,anon,authenticated;
ALTER TABLE public."farm_reset_requests" ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public."farmer_report_selections" FROM PUBLIC,anon,authenticated;
REVOKE ALL ("created_at","cycle_ids","farm_id","filters","id","name","owner_user_id","updated_at","viewed_at") ON TABLE public."farmer_report_selections" FROM PUBLIC,anon,authenticated;
ALTER TABLE public."farmer_report_selections" ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public."farms" FROM PUBLIC,anon,authenticated;
REVOKE ALL ("archived_at","created_at","currency","id","latitude","location_text","longitude","name","owner_user_id","timezone","updated_at") ON TABLE public."farms" FROM PUBLIC,anon,authenticated;
ALTER TABLE public."farms" ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public."feed_prices" FROM PUBLIC,anon,authenticated;
REVOKE ALL ("created_at","created_by_admin","currency","effective_from","effective_to","feed_product_id","id","price_per_kg") ON TABLE public."feed_prices" FROM PUBLIC,anon,authenticated;
ALTER TABLE public."feed_prices" ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public."feed_products" FROM PUBLIC,anon,authenticated;
REVOKE ALL ("active","brand","created_at","id","platform_managed","product_name","species_scope","stage","updated_at") ON TABLE public."feed_products" FROM PUBLIC,anon,authenticated;
ALTER TABLE public."feed_products" ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public."feed_rules" FROM PUBLIC,anon,authenticated;
REVOKE ALL ("active","created_at","created_by","effective_from","effective_to","feed_percent","id","max_abw_g","min_abw_g","species","version") ON TABLE public."feed_rules" FROM PUBLIC,anon,authenticated;
ALTER TABLE public."feed_rules" ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public."growth_benchmark_days" FROM PUBLIC,anon,authenticated;
REVOKE ALL ("benchmark_id","doc","expected_abw_g") ON TABLE public."growth_benchmark_days" FROM PUBLIC,anon,authenticated;
ALTER TABLE public."growth_benchmark_days" ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public."growth_benchmarks" FROM PUBLIC,anon,authenticated;
REVOKE ALL ("active","created_at","id","region_code","source","species","version") ON TABLE public."growth_benchmarks" FROM PUBLIC,anon,authenticated;
ALTER TABLE public."growth_benchmarks" ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public."harvest_awards" FROM PUBLIC,anon,authenticated;
REVOKE ALL ("confirmed_at","confirmed_by","invite_id","message_id","opportunity_id","price_per_kg") ON TABLE public."harvest_awards" FROM PUBLIC,anon,authenticated;
ALTER TABLE public."harvest_awards" ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public."harvest_finalizations" FROM PUBLIC,anon,authenticated;
REVOKE ALL ("buyer_final_accepted_at","completed_at","farmer_final_accepted_at","final_count","final_price_per_kg","final_weight_kg","harvest_id","revenue") ON TABLE public."harvest_finalizations" FROM PUBLIC,anon,authenticated;
ALTER TABLE public."harvest_finalizations" ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public."harvest_invites" FROM PUBLIC,anon,authenticated;
REVOKE ALL ("buyer_id","id","opportunity_id","outcome") ON TABLE public."harvest_invites" FROM PUBLIC,anon,authenticated;
ALTER TABLE public."harvest_invites" ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public."harvest_messages" FROM PUBLIC,anon,authenticated;
REVOKE ALL ("body","created_at","id","invite_id","price_per_kg","sender_role") ON TABLE public."harvest_messages" FROM PUBLIC,anon,authenticated;
ALTER TABLE public."harvest_messages" ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public."harvest_opportunities" FROM PUBLIC,anon,authenticated;
REVOKE ALL ("closed_at","count_per_kg","created_at","created_by","details","estimated_biomass_kg","farm_name","harvest_date","id","location","pond_id","pond_name","species","status","winning_price_per_kg") ON TABLE public."harvest_opportunities" FROM PUBLIC,anon,authenticated;
ALTER TABLE public."harvest_opportunities" ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public."harvest_submissions" FROM PUBLIC,anon,authenticated;
REVOKE ALL ("count_value","harvest_id","id","notes","party_type","party_user_id","price_per_kg","revision","submitted_at","superseded_at","weight_kg") ON TABLE public."harvest_submissions" FROM PUBLIC,anon,authenticated;
ALTER TABLE public."harvest_submissions" ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public."harvests" FROM PUBLIC,anon,authenticated;
REVOKE ALL ("completed_at","created_at","deal_id","harvest_date","id","pond_id","status","updated_at") ON TABLE public."harvests" FROM PUBLIC,anon,authenticated;
ALTER TABLE public."harvests" ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public."hatchery_join_requests" FROM PUBLIC,anon,authenticated;
REVOKE ALL ("applicant_notes","applicant_user_id","contact_person","full_address","hatchery_name","id","location","mobile","registration_number","review_note","reviewed_at","reviewed_by","status","submitted_at","supports_tiger","supports_vannamei","updated_at") ON TABLE public."hatchery_join_requests" FROM PUBLIC,anon,authenticated;
ALTER TABLE public."hatchery_join_requests" ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public."hatchery_profiles" FROM PUBLIC,anon,authenticated;
REVOKE ALL ("company_name","created_at","id","location","mobile","rating","updated_at","user_id","verification_status") ON TABLE public."hatchery_profiles" FROM PUBLIC,anon,authenticated;
ALTER TABLE public."hatchery_profiles" ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public."hatchery_species_availability" FROM PUBLIC,anon,authenticated;
REVOKE ALL ("hatchery_id","id","is_available","quantity_available","species","updated_at") ON TABLE public."hatchery_species_availability" FROM PUBLIC,anon,authenticated;
ALTER TABLE public."hatchery_species_availability" ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public."inventory_allocations" FROM PUBLIC,anon,authenticated;
REVOKE ALL ("id","quantity","receipt_id","unit_cost","usage_id") ON TABLE public."inventory_allocations" FROM PUBLIC,anon,authenticated;
ALTER TABLE public."inventory_allocations" ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public."inventory_products" FROM PUBLIC,anon,authenticated;
REVOKE ALL ("archived_at","archived_by","brand","category","created_at","ever_used","farm_id","feed_code","feed_number","feed_product_id","id","name","out_of_stock_since","package_unit","package_weight","retired_at","selection_hidden","unit") ON TABLE public."inventory_products" FROM PUBLIC,anon,authenticated;
ALTER TABLE public."inventory_products" ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public."inventory_receipts" FROM PUBLIC,anon,authenticated;
REVOKE ALL ("actor_name_snapshot","actor_role_snapshot","edited_quantity","edited_unit","entered_by","ever_used","fifo_sequence","frozen_unit_cost","id","previous_quantity","product_id","quantity","quantity_after","received_at","record_date","remaining","request_payload","revision","total_cost","usage_blocked_at","usage_blocked_by") ON TABLE public."inventory_receipts" FROM PUBLIC,anon,authenticated;
ALTER TABLE public."inventory_receipts" ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public."inventory_removal_allocations" FROM PUBLIC,anon,authenticated;
REVOKE ALL ("id","quantity","receipt_id","removal_id","unit_cost") ON TABLE public."inventory_removal_allocations" FROM PUBLIC,anon,authenticated;
ALTER TABLE public."inventory_removal_allocations" ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public."inventory_removals" FROM PUBLIC,anon,authenticated;
REVOKE ALL ("cost","created_at","edited_quantity","edited_unit","entered_by","id","product_id","quantity","record_date","request_payload","revision","stock_snapshot_at") ON TABLE public."inventory_removals" FROM PUBLIC,anon,authenticated;
ALTER TABLE public."inventory_removals" ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public."inventory_stock_totals" FROM PUBLIC,anon,authenticated;
REVOKE ALL ("product_id","quantity") ON TABLE public."inventory_stock_totals" FROM PUBLIC,anon,authenticated;
ALTER TABLE public."inventory_stock_totals" ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public."inventory_usage" FROM PUBLIC,anon,authenticated;
REVOKE ALL ("activity_date","cost","created_at","crop_id","entered_by","id","pond_id","preparation_id","product_id","quantity","source","source_key") ON TABLE public."inventory_usage" FROM PUBLIC,anon,authenticated;
ALTER TABLE public."inventory_usage" ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public."manual_expenses" FROM PUBLIC,anon,authenticated;
REVOKE ALL ("amount","category","created_at","crop_id","currency","cycle_edit_request_id","daily_input_type","description","entered_by","expense_date","id","pond_id","preparation_id","store_pl_record_id","updated_at") ON TABLE public."manual_expenses" FROM PUBLIC,anon,authenticated;
ALTER TABLE public."manual_expenses" ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public."notifications" FROM PUBLIC,anon,authenticated;
REVOKE ALL ("body","created_at","entity_id","entity_type","id","read_at","title","type","user_id") ON TABLE public."notifications" FROM PUBLIC,anon,authenticated;
ALTER TABLE public."notifications" ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public."platform_settings" FROM PUBLIC,anon,authenticated;
REVOKE ALL ("feature_flags","feed_average_days","id","max_count_age_days","pond_insights_protocol_version","updated_at","updated_by") ON TABLE public."platform_settings" FROM PUBLIC,anon,authenticated;
ALTER TABLE public."platform_settings" ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public."pond_activity_events" FROM PUBLIC,anon,authenticated;
REVOKE ALL ("activity_type","actor_name","after_value","before_value","category","crop_id","event_key","farm_id","financial_only","occurred_at","pond_id","pond_name","related_pond_id","related_pond_name","source_id","source_table","transaction_id") ON TABLE public."pond_activity_events" FROM PUBLIC,anon,authenticated;
ALTER TABLE public."pond_activity_events" ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public."pond_application_entries" FROM PUBLIC,anon,authenticated;
REVOKE ALL ("amount","application_date","catalog_item_id","created_at","currency","display_name_snapshot","entered_by","id","inventory_product_id","notes","pond_id","preparation_category_snapshot","preparation_id","product_type","quantity","treatment_date","unit","updated_at") ON TABLE public."pond_application_entries" FROM PUBLIC,anon,authenticated;
ALTER TABLE public."pond_application_entries" ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public."pond_block_members" FROM PUBLIC,anon,authenticated;
REVOKE ALL ("block_id","pond_id","user_id") ON TABLE public."pond_block_members" FROM PUBLIC,anon,authenticated;
ALTER TABLE public."pond_block_members" ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public."pond_blocks" FROM PUBLIC,anon,authenticated;
REVOKE ALL ("created_at","farm_id","id","name","user_id") ON TABLE public."pond_blocks" FROM PUBLIC,anon,authenticated;
ALTER TABLE public."pond_blocks" ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public."pond_crop_cycles" FROM PUBLIC,anon,authenticated;
REVOKE ALL ("batch_month","check_tray_count","closed_at","created_at","crop_name","culture_origin_date","cycle_number","effective_start_date","from_store","hatchery_name","id","pond_id","previous_feed_kg","previous_feed_through","registered_on","registration_kind","species","stocking_date") ON TABLE public."pond_crop_cycles" FROM PUBLIC,anon,authenticated;
ALTER TABLE public."pond_crop_cycles" ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public."pond_cycle_counters" FROM PUBLIC,anon,authenticated;
REVOKE ALL ("last_number","pond_id") ON TABLE public."pond_cycle_counters" FROM PUBLIC,anon,authenticated;
ALTER TABLE public."pond_cycle_counters" ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public."pond_cycle_edit_requests" FROM PUBLIC,anon,authenticated;
REVOKE ALL ("after_json","before_json","bonus_delta","cost_delta","created_at","crop_id","entered_by","id","pond_id","purchased_delta","request_payload") ON TABLE public."pond_cycle_edit_requests" FROM PUBLIC,anon,authenticated;
ALTER TABLE public."pond_cycle_edit_requests" ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public."pond_cycle_record_links" FROM PUBLIC,anon,authenticated;
REVOKE ALL ("category_snapshot","category_snapshot_captured","crop_id","display_name_snapshot","record_id","source_table") ON TABLE public."pond_cycle_record_links" FROM PUBLIC,anon,authenticated;
ALTER TABLE public."pond_cycle_record_links" ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public."pond_cycle_shares" FROM PUBLIC,anon,authenticated;
REVOKE ALL ("created_at","crop_id","enabled","published_by","share_code","updated_at") ON TABLE public."pond_cycle_shares" FROM PUBLIC,anon,authenticated;
ALTER TABLE public."pond_cycle_shares" ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public."pond_feed_day_details" FROM PUBLIC,anon,authenticated;
REVOKE ALL ("crop_id","entered_by","fasting","feed_date","feeding_time","notes","pond_id") ON TABLE public."pond_feed_day_details" FROM PUBLIC,anon,authenticated;
ALTER TABLE public."pond_feed_day_details" ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public."pond_feed_entries" FROM PUBLIC,anon,authenticated;
REVOKE ALL ("client_idempotency_key","cost_snapshot","created_at","crop_id","entered_by","feed_date","feed_product_id","id","inventory_product_id","pond_id","quantity_kg","session_label","session_number","unit_price_snapshot","updated_at") ON TABLE public."pond_feed_entries" FROM PUBLIC,anon,authenticated;
ALTER TABLE public."pond_feed_entries" ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public."pond_growth_observations" FROM PUBLIC,anon,authenticated;
REVOKE ALL ("abw_g","benchmark_id","benchmark_version","count_per_kg","created_at","created_by","doc","expected_abw_g","growth_status","id","observation_date","performance_percentage","pond_id","updated_at") ON TABLE public."pond_growth_observations" FROM PUBLIC,anon,authenticated;
ALTER TABLE public."pond_growth_observations" ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public."pond_harvest_records" FROM PUBLIC,anon,authenticated;
REVOKE ALL ("buyer_name","count_per_kg","created_at","crop_id","entered_by","harvest_date","id","is_partial","notes","pond_id","price_per_kg","total_price","updated_at","weight_kg") ON TABLE public."pond_harvest_records" FROM PUBLIC,anon,authenticated;
ALTER TABLE public."pond_harvest_records" ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public."pond_metric_snapshots" FROM PUBLIC,anon,authenticated;
REVOKE ALL ("average_daily_feed_kg","calculated_at","calculation_payload_json","daily_growth_g","estimated_biomass_kg","estimated_population","estimated_stock_value","estimated_survival_percent","fcr","feed_window_days","id","latest_count_sample_id","other_expenses","pond_id","rule_version","seed_cost","total_application_cost","total_expenditure","total_feed_cost","weekly_growth_g") ON TABLE public."pond_metric_snapshots" FROM PUBLIC,anon,authenticated;
ALTER TABLE public."pond_metric_snapshots" ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public."pond_nursery_transfer_allocations" FROM PUBLIC,anon,authenticated;
REVOKE ALL ("application_cost_rupees","destination_crop_id","destination_pond_id","feed_cost_rupees","other_cost_rupees","pl_cost_rupees","source_crop_id","source_pond_id","transfer_id","transport_cost_rupees") ON TABLE public."pond_nursery_transfer_allocations" FROM PUBLIC,anon,authenticated;
ALTER TABLE public."pond_nursery_transfer_allocations" ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public."pond_nursery_transfers" FROM PUBLIC,anon,authenticated;
REVOKE ALL ("created_at","destination_crop_id","destination_name_snapshot","destination_pond_id","entered_by","id","inherited_feed_kg","pl_shifted","previous_destination_pond_id","request_new_pond","share_percent","shift_date","shifted_weight_kg","shrimp_size_unit","shrimp_size_value","source_crop_id","source_name_snapshot","source_original_stocked_pl","source_pond_id","source_remaining_pl_before") ON TABLE public."pond_nursery_transfers" FROM PUBLIC,anon,authenticated;
ALTER TABLE public."pond_nursery_transfers" ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public."pond_preparations" FROM PUBLIC,anon,authenticated;
REVOKE ALL ("created_at","created_by","crop_id","first_record_date","id","pond_id") ON TABLE public."pond_preparations" FROM PUBLIC,anon,authenticated;
ALTER TABLE public."pond_preparations" ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public."pond_seed_stockings" FROM PUBLIC,anon,authenticated;
REVOKE ALL ("bonus_pl","created_at","crop_id","entered_by","id","pond_id","pond_name_snapshot","purchased_pl","request_key","seed_agreement_id","source_kind","source_transfer_id","stocking_date","supplier_name","total_pl") ON TABLE public."pond_seed_stockings" FROM PUBLIC,anon,authenticated;
ALTER TABLE public."pond_seed_stockings" ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public."pond_share_lookup_limits" FROM PUBLIC,anon,authenticated;
REVOKE ALL ("attempts","scope","user_id","window_started_at") ON TABLE public."pond_share_lookup_limits" FROM PUBLIC,anon,authenticated;
ALTER TABLE public."pond_share_lookup_limits" ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public."pond_share_successful_lookups" FROM PUBLIC,anon,authenticated;
REVOKE ALL ("crop_id","user_id") ON TABLE public."pond_share_successful_lookups" FROM PUBLIC,anon,authenticated;
ALTER TABLE public."pond_share_successful_lookups" ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public."pond_stars" FROM PUBLIC,anon,authenticated;
REVOKE ALL ("pond_id","user_id") ON TABLE public."pond_stars" FROM PUBLIC,anon,authenticated;
ALTER TABLE public."pond_stars" ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public."pond_tray_checks" FROM PUBLIC,anon,authenticated;
REVOKE ALL ("check_after_minutes","checking_at","created_at","crop_id","entered_by","feed_number","feeding_at","feeding_date","id","pond_id","readings","updated_at") ON TABLE public."pond_tray_checks" FROM PUBLIC,anon,authenticated;
ALTER TABLE public."pond_tray_checks" ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public."pond_vibrio_reports" FROM PUBLIC,anon,authenticated;
REVOKE ALL ("created_at","crop_id","entered_by","green_colonies","id","notes","pond_id","preparation_id","report_date","total_bacteria_count","total_vibrio_count","updated_at","yellow_colonies") ON TABLE public."pond_vibrio_reports" FROM PUBLIC,anon,authenticated;
ALTER TABLE public."pond_vibrio_reports" ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public."pond_water_reports" FROM PUBLIC,anon,authenticated;
REVOKE ALL ("ammonia_basis","bicarbonates","calcium","carbonates","chloride","created_at","crop_id","days_of_culture","dissolved_oxygen","entered_by","id","ionised_ammonia","magnesium","nitrates","nitrite_basis","nitrites","notes","ph","ph_evening","ph_morning","pond_area_acres","pond_id","potassium","preparation_id","report_date","salinity","shrimp_distress","sodium","temperature","total_alkalinity","total_ammonia","total_green_colonies","total_hardness","total_yellow_colonies","un_ionised_ammonia","updated_at","water_depth_feet") ON TABLE public."pond_water_reports" FROM PUBLIC,anon,authenticated;
ALTER TABLE public."pond_water_reports" ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public."ponds" FROM PUBLIC,anon,authenticated;
REVOKE ALL ("area","area_acres","area_hectares","area_square_meters","area_unit","batch_month","bonus_pl","boundary_geojson","centroid_latitude","centroid_longitude","check_tray_count","closed_at","created_at","created_by","culture_origin_date","depth","depth_meters","depth_unit","farm_id","hatchery_name","id","initial_estimated_survivors","initial_survival_percent","location_created_at","location_text","location_updated_at","map_boundary_geojson","map_boundary_updated_at","name","notes","nursery_effective_date","pin_latitude","pin_longitude","pin_updated_at","planned_stocking_date","planned_total_seed","purchased_pl","species","status","stocking_date","total_stocked_pl","updated_at") ON TABLE public."ponds" FROM PUBLIC,anon,authenticated;
ALTER TABLE public."ponds" ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public."profiles" FROM PUBLIC,anon,authenticated;
REVOKE ALL ("created_at","full_name","id","mobile","preferred_language","status","updated_at","user_type") ON TABLE public."profiles" FROM PUBLIC,anon,authenticated;
ALTER TABLE public."profiles" ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public."reference_price_lists" FROM PUBLIC,anon,authenticated;
REVOKE ALL ("is_published","market_key","price_date","species","updated_at") ON TABLE public."reference_price_lists" FROM PUBLIC,anon,authenticated;
ALTER TABLE public."reference_price_lists" ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public."reference_shrimp_prices" FROM PUBLIC,anon,authenticated;
REVOKE ALL ("count_value","created_at","created_by","id","market_location","price_date","price_per_kg","species") ON TABLE public."reference_shrimp_prices" FROM PUBLIC,anon,authenticated;
ALTER TABLE public."reference_shrimp_prices" ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public."reviews" FROM PUBLIC,anon,authenticated;
REVOKE ALL ("created_at","dimensions","id","rating","review_text","reviewer_user_id","source_transaction_id","source_transaction_type","status","subject_id","subject_type","updated_at") ON TABLE public."reviews" FROM PUBLIC,anon,authenticated;
ALTER TABLE public."reviews" ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public."safety_events" FROM PUBLIC,anon,authenticated;
REVOKE ALL ("donts","dos","id","published","sort_order","summary","title","updated_at","updated_by") ON TABLE public."safety_events" FROM PUBLIC,anon,authenticated;
ALTER TABLE public."safety_events" ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public."seed_agreements" FROM PUBLIC,anon,authenticated;
REVOKE ALL ("batch_lot","bonus_seed","created_at","farm_id","farm_name_snapshot","farmer_accepted_at","farmer_name_snapshot","farmer_user_id","hatchery_accepted_at","hatchery_id","id","notes","price_per_seed","pricing_unit","purchase_date","purchased_seed","request_key","response_note","seed_per_packet","species","status","total_packets","updated_at") ON TABLE public."seed_agreements" FROM PUBLIC,anon,authenticated;
ALTER TABLE public."seed_agreements" ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public."seed_pond_allocations" FROM PUBLIC,anon,authenticated;
REVOKE ALL ("created_at","id","pond_id","quantity_allocated","seed_agreement_id") ON TABLE public."seed_pond_allocations" FROM PUBLIC,anon,authenticated;
ALTER TABLE public."seed_pond_allocations" ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public."shared_pond_stars" FROM PUBLIC,anon,authenticated;
REVOKE ALL ("share_code","user_id") ON TABLE public."shared_pond_stars" FROM PUBLIC,anon,authenticated;
ALTER TABLE public."shared_pond_stars" ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public."store_activity_events" FROM PUBLIC,anon,authenticated;
REVOKE ALL ("activity_type","actor_name","after_value","before_value","details_saved","event_key","farm_id","occurred_at","product_name") ON TABLE public."store_activity_events" FROM PUBLIC,anon,authenticated;
ALTER TABLE public."store_activity_events" ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public."store_entry_edit_requests" FROM PUBLIC,anon,authenticated;
REVOKE ALL ("created_at","entered_by","entry_id","farm_id","id","payload","previous_value") ON TABLE public."store_entry_edit_requests" FROM PUBLIC,anon,authenticated;
ALTER TABLE public."store_entry_edit_requests" ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public."store_lifecycle_requests" FROM PUBLIC,anon,authenticated;
REVOKE ALL ("created_at","entered_by","farm_id","id","payload","previous_value") ON TABLE public."store_lifecycle_requests" FROM PUBLIC,anon,authenticated;
ALTER TABLE public."store_lifecycle_requests" ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public."store_pl_cost_movements" FROM PUBLIC,anon,authenticated;
REVOKE ALL ("cost_delta","created_at","farm_id","quantity_delta","store_pl_record_id") ON TABLE public."store_pl_cost_movements" FROM PUBLIC,anon,authenticated;
ALTER TABLE public."store_pl_cost_movements" ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public."store_pl_records" FROM PUBLIC,anon,authenticated;
REVOKE ALL ("bonus_pl","created_at","cycle_edit_request_id","each_pl_price_rupees","entered_by","ever_used","farm_id","frozen_landed_unit_cost","id","purchased_pl","record_date","removing","request_payload","revision","total_pl","total_pl_price","transportation_charges") ON TABLE public."store_pl_records" FROM PUBLIC,anon,authenticated;
ALTER TABLE public."store_pl_records" ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public."store_pl_removal_requests" FROM PUBLIC,anon,authenticated;
REVOKE ALL ("request_payload","store_pl_record_id") ON TABLE public."store_pl_removal_requests" FROM PUBLIC,anon,authenticated;
ALTER TABLE public."store_pl_removal_requests" ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public."store_purchase_deletions" FROM PUBLIC,anon,authenticated;
REVOKE ALL ("created_at","entered_by","entry_id","farm_id","kind","payload","previous_value","request_id") ON TABLE public."store_purchase_deletions" FROM PUBLIC,anon,authenticated;
ALTER TABLE public."store_purchase_deletions" ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON FUNCTION public.set_updated_at() FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.set_updated_at() TO anon;
GRANT EXECUTE ON FUNCTION public.set_updated_at() TO PUBLIC;
GRANT EXECUTE ON FUNCTION public.set_updated_at() TO authenticated;
REVOKE ALL ON FUNCTION public.is_expert_staff() FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.is_expert_staff() TO authenticated;
REVOKE ALL ON FUNCTION public.community_member() FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.community_member() TO authenticated;
REVOKE ALL ON FUNCTION public.keep_record_pond() FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.keep_record_pond() TO anon;
GRANT EXECUTE ON FUNCTION public.keep_record_pond() TO PUBLIC;
GRANT EXECUTE ON FUNCTION public.keep_record_pond() TO authenticated;
REVOKE ALL ON FUNCTION public.is_platform_admin() FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.is_platform_admin() TO authenticated;
REVOKE ALL ON FUNCTION public.community_can_post() FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.community_can_post() TO authenticated;
REVOKE ALL ON FUNCTION public.valid_mobile(text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.valid_mobile(text) TO anon;
GRANT EXECUTE ON FUNCTION public.valid_mobile(text) TO PUBLIC;
GRANT EXECUTE ON FUNCTION public.valid_mobile(text) TO authenticated;
REVOKE ALL ON FUNCTION public.audit_pond_boundary() FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.current_report_farm() FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.current_report_farm() TO authenticated;
REVOKE ALL ON FUNCTION public.has_app_data_access() FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.has_app_data_access() TO authenticated;
REVOKE ALL ON FUNCTION public.can_view_marketplace() FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.can_view_marketplace() TO authenticated;
REVOKE ALL ON FUNCTION public.handle_new_auth_user() FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.bind_feed_record_crop() FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.capture_pond_activity() FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.capture_store_pl_cost() FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.get_pond_organization() FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.get_pond_organization() TO authenticated;
REVOKE ALL ON FUNCTION public.guard_store_lifecycle() FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.inherit_nursery_batch() FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.validate_buyer_mobile() FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.validate_buyer_mobile() TO anon;
GRANT EXECUTE ON FUNCTION public.validate_buyer_mobile() TO PUBLIC;
GRANT EXECUTE ON FUNCTION public.validate_buyer_mobile() TO authenticated;
REVOKE ALL ON FUNCTION public.validate_quick_record() FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.capture_store_activity() FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.guard_daily_lab_report() FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.pond_share_active_user() FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.set_cycle_registration() FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.set_cycle_registration() TO anon;
GRANT EXECUTE ON FUNCTION public.set_cycle_registration() TO PUBLIC;
GRANT EXECUTE ON FUNCTION public.set_cycle_registration() TO authenticated;
REVOKE ALL ON FUNCTION public.validate_farm_timezone() FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.validate_farm_timezone() TO anon;
GRANT EXECUTE ON FUNCTION public.validate_farm_timezone() TO PUBLIC;
GRANT EXECUTE ON FUNCTION public.validate_farm_timezone() TO authenticated;
REVOKE ALL ON FUNCTION public.validate_pond_boundary() FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.validate_vibrio_report() FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.audit_pond_location_pin() FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.prevent_second_stocking() FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.protect_reset_workspace() FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.snapshot_store_addition() FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.touch_pond_location_pin() FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.touch_sampling_revision() FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.assign_pond_cycle_number() FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.community_assert_posting() FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.get_farm_team(uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.get_farm_team(uuid) TO authenticated;
REVOKE ALL ON FUNCTION public.get_farmer_report_cycles() FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.get_farmer_report_cycles() TO authenticated;
REVOKE ALL ON FUNCTION public.guard_inventory_activity() FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.guard_inventory_activity() TO anon;
GRANT EXECUTE ON FUNCTION public.guard_inventory_activity() TO PUBLIC;
GRANT EXECUTE ON FUNCTION public.guard_inventory_activity() TO authenticated;
REVOKE ALL ON FUNCTION public.protect_store_pl_expense() FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.remember_pl_purchase_use() FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.can_write_pond(uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.can_write_pond(uuid) TO authenticated;
REVOKE ALL ON FUNCTION public.guard_harvest_observation() FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.guard_store_pond_activity() FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.inherit_nursery_crop_name() FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.is_farm_member(uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.is_farm_member(uuid) TO authenticated;
REVOKE ALL ON FUNCTION public.validate_feed_day_details() FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.validate_treatment_record() FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.can_access_pond(uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.can_access_pond(uuid) TO authenticated;
REVOKE ALL ON FUNCTION public.capture_initial_pond_stock() FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.get_pond_cycles(uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.get_pond_cycles(uuid) TO authenticated;
REVOKE ALL ON FUNCTION public.is_approved_buyer(uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.is_approved_buyer(uuid) TO authenticated;
REVOKE ALL ON FUNCTION public.protect_inline_feed_ledger() FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.require_store_feed_product() FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.track_reference_price_list() FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.validate_count_sample_date() FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.clear_deleted_farm_metadata() FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.get_store_access(uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.get_store_access(uuid) TO authenticated;
REVOKE ALL ON FUNCTION public.guard_reset_workspace_write() FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.remember_farm_record_origin() FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.audit_pond_boundary_location() FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.community_lock_replied_posts() FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.current_pond_crop(uuid) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.validate_daily_other_expense() FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.attach_store_pl_stocking_cost() FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.bind_pond_preparation_to_crop() FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.capture_store_product_details() FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.farm_reset_record_farm(jsonb) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.invalidate_sampling_estimates() FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.preview_farm_reset(uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.preview_farm_reset(uuid) TO authenticated;
REVOKE ALL ON FUNCTION public.track_store_product_selection() FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.validate_farm_pond_assignment() FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.can_add_store_stock(uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.can_add_store_stock(uuid) TO authenticated;
REVOKE ALL ON FUNCTION public.capture_pond_cycle_record_link() FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.capture_store_activity_details() FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.capture_store_product_activity() FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.close_pond_cycle(uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.close_pond_cycle(uuid) TO authenticated;
REVOKE ALL ON FUNCTION public.enforce_nursery_effective_date() FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.farm_reset_deleting(jsonb) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.get_inventory_stock(uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.get_inventory_stock(uuid) TO authenticated;
REVOKE ALL ON FUNCTION public.get_pond_financials(uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.get_pond_financials(uuid) TO authenticated;
REVOKE ALL ON FUNCTION public.get_pond_preparation_summaries() FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.get_pond_preparation_summaries() TO authenticated;
REVOKE ALL ON FUNCTION public.guard_store_product_definition() FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.normalize_store_variant_insert() FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.owns_inventory_farm(uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.owns_inventory_farm(uuid) TO authenticated;
REVOKE ALL ON FUNCTION public.prevent_store_pl_record_change() FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.require_stocked_pond_operation() FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.get_store_pl_balance(uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.get_store_pl_balance(uuid) TO authenticated;
REVOKE ALL ON FUNCTION public.guard_store_purchase_usage_date() FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.prevent_duplicate_pond_identity() FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.remember_inventory_purchase_use() FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.require_store_treatment_product() FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.start_quick_cycle(uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.start_quick_cycle(uuid) TO authenticated;
REVOKE ALL ON FUNCTION public.validate_pond_boundary_location() FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.bind_initial_pond_cycle_expenses() FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.farm_reset_pond_setup(uuid) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.get_pond_edit_context(uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.get_pond_edit_context(uuid) TO authenticated;
REVOKE ALL ON FUNCTION public.get_running_farm_overview_inputs() FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.get_running_farm_overview_inputs() TO authenticated;
REVOKE ALL ON FUNCTION public.get_shared_pond_cycle(text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.get_shared_pond_cycle(text) TO authenticated;
REVOKE ALL ON FUNCTION public.get_store_batch_usage(uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.get_store_batch_usage(uuid) TO authenticated;
REVOKE ALL ON FUNCTION public.get_store_crop_report(uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.get_store_crop_report(uuid) TO authenticated;
REVOKE ALL ON FUNCTION public.reconcile_nursery_expense_change() FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.reset_store_total_after_purchase() FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.revoke_closed_pond_cycle_sharing() FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.set_pond_application_recorded_at() FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.validate_water_report_parameters() FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.get_farm_report_cycles(uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.get_farm_report_cycles(uuid) TO authenticated;
REVOKE ALL ON FUNCTION public.get_pond_cycle_sharing(uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.get_pond_cycle_sharing(uuid) TO authenticated;
REVOKE ALL ON FUNCTION public.protect_pond_cycle_history_record() FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.refresh_biomass_after_feed_change() FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.store_product_name_key(text) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.store_product_selectable(uuid) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.validate_feeding_tray_observation() FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.withdraw_buyer_deal(uuid) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.capture_store_activity_edit_values() FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.community_photo_visible(text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.community_photo_visible(text) TO authenticated;
REVOKE ALL ON FUNCTION public.get_other_expense_input(uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.get_other_expense_input(uuid) TO authenticated;
REVOKE ALL ON FUNCTION public.get_starred_shared_pond(text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.get_starred_shared_pond(text) TO authenticated;
REVOKE ALL ON FUNCTION public.prevent_duplicate_active_pond_name() FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.refresh_biomass_after_count_change() FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.reprice_store_pl_ledger(uuid) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.can_view_pond_financials(uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.can_view_pond_financials(uuid) TO authenticated;
REVOKE ALL ON FUNCTION public.cancel_harvest_opportunity(uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.cancel_harvest_opportunity(uuid) TO authenticated;
REVOKE ALL ON FUNCTION public.get_farm_overview_inputs(uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.get_farm_overview_inputs(uuid) TO authenticated;
REVOKE ALL ON FUNCTION public.get_inventory_crop_usage(uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.get_inventory_crop_usage(uuid) TO authenticated;
REVOKE ALL ON FUNCTION public.get_inventory_pond_usage(uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.get_inventory_pond_usage(uuid) TO authenticated;
REVOKE ALL ON FUNCTION public.pond_preparation_summary(uuid) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.prevent_deleted_pond_record_restore() FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.recalculate_pond_metrics(uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.recalculate_pond_metrics(uuid) TO authenticated;
REVOKE ALL ON FUNCTION public.reconcile_nursery_feed_entry_change() FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.search_shared_pond_cycle(text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.search_shared_pond_cycle(text) TO authenticated;
REVOKE ALL ON FUNCTION public.set_pond_preparation_record_context() FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.store_cycle_is_protected(uuid) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.forget_unused_store_product(uuid) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.get_live_pond_stock_value(uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.get_live_pond_stock_value(uuid) TO authenticated;
REVOKE ALL ON FUNCTION public.get_pond_cycle_financials(uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.get_pond_cycle_financials(uuid) TO authenticated;
REVOKE ALL ON FUNCTION public.prevent_deleted_store_purchase_reuse() FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.reconcile_nursery_store_entry_change() FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.restore_inventory_product_with_stock() FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.shared_pond_cycle_summary(text) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.can_read_farm_feed_product(uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.can_read_farm_feed_product(uuid) TO authenticated;
REVOKE ALL ON FUNCTION public.community_photo_unattached(text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.community_photo_unattached(text) TO authenticated;
REVOKE ALL ON FUNCTION public.consume_pond_share_lookup(text) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.get_farm_pond_organization(uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.get_farm_pond_organization(uuid) TO authenticated;
REVOKE ALL ON FUNCTION public.move_preparation_for_nursery_stocking() FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.set_initial_user_type(user_type) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.set_initial_user_type(user_type) TO authenticated;
REVOKE ALL ON FUNCTION public.canonical_store_feed_brand(text) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.confirm_harvest_offer(uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.confirm_harvest_offer(uuid) TO authenticated;
REVOKE ALL ON FUNCTION public.get_pond_insight_financials(uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.get_pond_insight_financials(uuid) TO authenticated;
REVOKE ALL ON FUNCTION public.calculate_pond_boundary(jsonb) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.claim_farm_invitation(text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.claim_farm_invitation(text) TO authenticated;
REVOKE ALL ON FUNCTION public.community_review_report(uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.community_review_report(uuid) TO authenticated;
REVOKE ALL ON FUNCTION public.get_pond_crop_feed_breakdown(uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.get_pond_crop_feed_breakdown(uuid) TO authenticated;
REVOKE ALL ON FUNCTION public.get_pond_operational_metrics(uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.get_pond_operational_metrics(uuid) TO authenticated;
REVOKE ALL ON FUNCTION public.get_pond_preparation_history(uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.get_pond_preparation_history(uuid) TO authenticated;
REVOKE ALL ON FUNCTION public.normalize_store_product_name(text) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.pond_stock_valuation_details(uuid) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.refresh_feed_derived_biomass(uuid) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.reprice_inventory_receipt(uuid) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.pond_cycle_history_feed_total(uuid) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.prevent_deleted_tray_observation_restore() FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.reconcile_nursery_store_costs(uuid) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.store_activity_value(text,jsonb) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.store_receipt_is_protected(uuid) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.confirm_seed_agreement(uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.confirm_seed_agreement(uuid) TO authenticated;
REVOKE ALL ON FUNCTION public.pond_activity_value(text,jsonb) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.store_receipt_purchase_date(uuid) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.pond_insights_feed_percent(numeric) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.pond_insights_feed_percent(numeric) TO anon;
GRANT EXECUTE ON FUNCTION public.pond_insights_feed_percent(numeric) TO PUBLIC;
GRANT EXECUTE ON FUNCTION public.pond_insights_feed_percent(numeric) TO authenticated;
REVOKE ALL ON FUNCTION public.pond_insights_selected_snapshot(uuid) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.get_store_pl_available_purchases(uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.get_store_pl_available_purchases(uuid) TO authenticated;
REVOKE ALL ON FUNCTION public.pond_insights_stock(uuid,date) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.accept_harvest_finalization(uuid) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.store_pl_purchase_is_protected(uuid) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.farm_reset_json_references(jsonb,uuid[]) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.pond_share_fields(jsonb,text[]) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.crop_feed_breakdown(uuid,date) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.get_pond_cycle_history(uuid,uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.get_pond_cycle_history(uuid,uuid) TO authenticated;
REVOKE ALL ON FUNCTION public.nursery_crop_totals(uuid,date) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.pond_cycle_inherited_unpriced_costs(uuid) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.redate_inventory_usage(uuid,date) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.create_pond_block(text,uuid[]) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.create_pond_block(text,uuid[]) TO authenticated;
REVOKE ALL ON FUNCTION public.ensure_pond_preparation(uuid,uuid) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.capture_store_activity_row(text,jsonb) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.reconcile_nursery_crop(uuid,uuid[]) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.start_harvest(uuid,date) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.remove_farm_team_member(uuid,uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.remove_farm_team_member(uuid,uuid) TO authenticated;
REVOKE ALL ON FUNCTION public.save_harvest_observation(uuid,jsonb) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.save_harvest_observation(uuid,jsonb) TO authenticated;
REVOKE ALL ON FUNCTION public.store_activity_is_protected(uuid,date) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.pond_insights_total_feed(uuid,date) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.pond_insights_total_feed(uuid,date) TO authenticated;
REVOKE ALL ON FUNCTION public.pond_preparation_first_date(uuid,uuid) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.save_store_activity_details(text,jsonb,jsonb) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.delete_farmer_report_selection(uuid,uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.delete_farmer_report_selection(uuid,uuid) TO authenticated;
REVOKE ALL ON FUNCTION public.pond_insights_weight(numeric,integer) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.pond_insights_weight(numeric,integer) TO anon;
GRANT EXECUTE ON FUNCTION public.pond_insights_weight(numeric,integer) TO PUBLIC;
GRANT EXECUTE ON FUNCTION public.pond_insights_weight(numeric,integer) TO authenticated;
REVOKE ALL ON FUNCTION public.set_pond_cycle_sharing(uuid,text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.set_pond_cycle_sharing(uuid,text) TO authenticated;
REVOKE ALL ON FUNCTION public.community_set_like(uuid,boolean) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.community_set_like(uuid,boolean) TO authenticated;
REVOKE ALL ON FUNCTION public.respond_to_buyer_deal(uuid,boolean) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.resize_inventory_usage(uuid,numeric) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.set_technician_access(uuid,boolean) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.set_technician_access(uuid,boolean) TO authenticated;
REVOKE ALL ON FUNCTION public.moderate_review(uuid,review_status) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.moderate_review(uuid,review_status) TO authenticated;
REVOKE ALL ON FUNCTION public.save_feeding_tray_observation(uuid,jsonb) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.save_feeding_tray_observation(uuid,jsonb) TO authenticated;
REVOKE ALL ON FUNCTION public.pond_cycle_feed_display_name(uuid,uuid) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.get_store_purchase_dependencies(uuid,uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.get_store_purchase_dependencies(uuid,uuid) TO authenticated;
REVOKE ALL ON FUNCTION public.save_feeding_tray_observations(uuid,jsonb) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.save_feeding_tray_observations(uuid,jsonb) TO authenticated;
REVOKE ALL ON FUNCTION public.store_category_only_change(jsonb,jsonb) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.nursery_allocation_quote(uuid,date,bigint) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.pond_cycle_application_category(uuid,uuid) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.reconcile_store_costs_after_reprice(uuid,uuid[]) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.update_pond_block(uuid,text,uuid[]) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.update_pond_block(uuid,text,uuid[]) TO authenticated;
REVOKE ALL ON FUNCTION public.reset_farm_data(uuid,uuid,text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.reset_farm_data(uuid,uuid,text) TO authenticated;
REVOKE ALL ON FUNCTION public.set_platform_application_active(uuid,boolean) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.set_platform_application_active(uuid,boolean) TO authenticated;
REVOKE ALL ON FUNCTION public.create_farm_pond_block(uuid,text,uuid[]) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.create_farm_pond_block(uuid,text,uuid[]) TO authenticated;
REVOKE ALL ON FUNCTION public.create_farm_workspace(text,text,uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.create_farm_workspace(text,text,uuid) TO authenticated;
REVOKE ALL ON FUNCTION public.reconcile_nursery_feed_after_edit(uuid,date) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.send_harvest_message(uuid,text,numeric) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.send_harvest_message(uuid,text,numeric) TO authenticated;
REVOKE ALL ON FUNCTION public.set_pond_starred(uuid,text,boolean) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.set_pond_starred(uuid,text,boolean) TO authenticated;
REVOKE ALL ON FUNCTION public.resolve_store_edit_product(uuid,jsonb,text) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.community_block_user(uuid,boolean,text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.community_block_user(uuid,boolean,text) TO authenticated;
REVOKE ALL ON FUNCTION public.get_store_edit_history(uuid,integer,integer) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.get_store_edit_history(uuid,integer,integer) TO authenticated;
REVOKE ALL ON FUNCTION public.save_pond_record_entries(uuid,boolean,jsonb) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.save_pond_record_entries(uuid,boolean,jsonb) TO authenticated;
REVOKE ALL ON FUNCTION public.delete_feed(uuid,date,integer) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.delete_feed(uuid,date,integer) TO authenticated;
REVOKE ALL ON FUNCTION public.get_store_stock_history(uuid,integer,integer) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.get_store_stock_history(uuid,integer,integer) TO authenticated;
REVOKE ALL ON FUNCTION public.get_farm_reset_cleanup(uuid,uuid,text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.get_farm_reset_cleanup(uuid,uuid,text) TO authenticated;
REVOKE ALL ON FUNCTION public.update_daily_report_observation(text,uuid,jsonb) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.update_daily_report_observation(text,uuid,jsonb) TO authenticated;
REVOKE ALL ON FUNCTION public.reset_farm_data_cleanly(uuid,uuid,text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.reset_farm_data_cleanly(uuid,uuid,text) TO authenticated;
REVOKE ALL ON FUNCTION public.set_store_variant_retired(uuid,uuid,boolean) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.set_store_variant_retired(uuid,uuid,boolean) TO authenticated;
REVOKE ALL ON FUNCTION public.community_remove_post(uuid,uuid,text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.community_remove_post(uuid,uuid,text) TO authenticated;
REVOKE ALL ON FUNCTION public.get_store_monthly_consumption(uuid,date,uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.get_store_monthly_consumption(uuid,date,uuid) TO authenticated;
REVOKE ALL ON FUNCTION public.respond_seed_purchase(uuid,boolean,text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.respond_seed_purchase(uuid,boolean,text) TO authenticated;
REVOKE ALL ON FUNCTION public.capture_store_activity_details_row(text,jsonb,boolean) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.reset_farm_data_completely(uuid,uuid,text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.reset_farm_data_completely(uuid,uuid,text) TO authenticated;
REVOKE ALL ON FUNCTION public.resolve_store_category_product(uuid,uuid,text) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.allocate_seed_to_pond(uuid,uuid,bigint) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.allocate_seed_to_pond(uuid,uuid,bigint) TO authenticated;
REVOKE ALL ON FUNCTION public.generate_farmer_cycle_report(uuid,uuid[],uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.generate_farmer_cycle_report(uuid,uuid[],uuid) TO authenticated;
REVOKE ALL ON FUNCTION public.set_inventory_product_archived(uuid,uuid,boolean) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.set_inventory_product_archived(uuid,uuid,boolean) TO authenticated;
REVOKE ALL ON FUNCTION public.save_other_expense_inputs(uuid,uuid,date,jsonb) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.save_other_expense_inputs(uuid,uuid,date,jsonb) TO authenticated;
REVOKE ALL ON FUNCTION public.review_buyer_join_request(uuid,boolean,text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.review_buyer_join_request(uuid,boolean,text) TO authenticated;
REVOKE ALL ON FUNCTION public.store_edit_history_before_lifecycle(uuid,integer,integer) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.community_report(uuid,uuid,text,text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.community_report(uuid,uuid,text,text) TO authenticated;
REVOKE ALL ON FUNCTION public.save_farmer_report_selection(uuid,text,uuid[],uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.save_farmer_report_selection(uuid,text,uuid[],uuid) TO authenticated;
REVOKE ALL ON FUNCTION public.review_hatchery_join_request(uuid,boolean,text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.review_hatchery_join_request(uuid,boolean,text) TO authenticated;
REVOKE ALL ON FUNCTION public.get_store_edit_history_before_categories(uuid,integer,integer) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.pond_preparation_record_allowed(uuid,uuid,uuid,date) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.community_delete_own_post(uuid,uuid,integer) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.community_delete_own_post(uuid,uuid,integer) TO authenticated;
REVOKE ALL ON FUNCTION public.delete_store_removal(uuid,uuid,uuid,bigint) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.delete_store_removal(uuid,uuid,uuid,bigint) TO authenticated;
REVOKE ALL ON FUNCTION public.community_add_answer(uuid,text,uuid,uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.community_add_answer(uuid,text,uuid,uuid) TO authenticated;
REVOKE ALL ON FUNCTION public.correct_pond_stocking(uuid,bigint,bigint,date) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.correct_pond_stocking(uuid,bigint,bigint,date) TO authenticated;
REVOKE ALL ON FUNCTION public.delete_harvest_observation(uuid,uuid,timestamp with time zone) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.delete_harvest_observation(uuid,uuid,timestamp with time zone) TO authenticated;
REVOKE ALL ON FUNCTION public.delete_sampling_observation(uuid,uuid,timestamp with time zone) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.delete_sampling_observation(uuid,uuid,timestamp with time zone) TO authenticated;
REVOKE ALL ON FUNCTION public.remove_inventory_stock(uuid,uuid,uuid,numeric,text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.remove_inventory_stock(uuid,uuid,uuid,numeric,text) TO authenticated;
REVOKE ALL ON FUNCTION public.save_current_reference_price_batch(species,text,jsonb,jsonb) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.save_current_reference_price_batch(species,text,jsonb,jsonb) TO authenticated;
REVOKE ALL ON FUNCTION public.save_inventory_treatment(uuid,uuid,date,uuid,numeric) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.save_inventory_treatment(uuid,uuid,date,uuid,numeric) TO authenticated;
REVOKE ALL ON FUNCTION public.community_create_question(text,text,text,uuid,text[]) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.community_create_question(text,text,text,uuid,text[]) TO authenticated;
REVOKE ALL ON FUNCTION public.delete_other_expense_input(uuid,uuid,uuid,timestamp with time zone) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.delete_other_expense_input(uuid,uuid,uuid,timestamp with time zone) TO authenticated;
REVOKE ALL ON FUNCTION public.community_feed(text,text,text,integer,integer,uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.community_feed(text,text,text,integer,integer,uuid) TO authenticated;
REVOKE ALL ON FUNCTION public.delete_feeding_tray_observation(uuid,uuid,timestamp with time zone) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.delete_feeding_tray_observation(uuid,uuid,timestamp with time zone) TO authenticated;
REVOKE ALL ON FUNCTION public.get_pond_activity(uuid,timestamp with time zone,text,integer) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.get_pond_activity(uuid,timestamp with time zone,text,integer) TO authenticated;
REVOKE ALL ON FUNCTION public.delete_store_purchase(uuid,uuid,uuid,text,bigint) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.delete_store_purchase(uuid,uuid,uuid,text,bigint) TO authenticated;
REVOKE ALL ON FUNCTION public.get_store_activity(uuid,timestamp with time zone,text,integer) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.get_store_activity(uuid,timestamp with time zone,text,integer) TO authenticated;
REVOKE ALL ON FUNCTION public.save_reference_price_batch(species,date,text,jsonb,jsonb) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.save_reference_price_batch(species,date,text,jsonb,jsonb) TO authenticated;
REVOKE ALL ON FUNCTION public.create_pond_with_location(jsonb,numeric,numeric) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.create_pond_with_location(jsonb,numeric,numeric) TO authenticated;
REVOKE ALL ON FUNCTION public.update_platform_settings(integer,integer,jsonb) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.update_platform_settings(integer,integer,jsonb) TO authenticated;
REVOKE ALL ON FUNCTION public.submit_harvest(uuid,numeric,numeric,numeric,text) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.create_pond_with_initial_costs(jsonb,numeric,numeric) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.create_pond_with_initial_costs(jsonb,numeric,numeric) TO authenticated;
REVOKE ALL ON FUNCTION public.create_pond_with_location_text(jsonb,numeric,numeric) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.create_pond_with_location_text(jsonb,numeric,numeric) TO authenticated;
REVOKE ALL ON FUNCTION public.start_quick_cycle_with_costs(uuid,numeric,numeric) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.start_quick_cycle_with_costs(uuid,numeric,numeric) TO authenticated;
REVOKE ALL ON FUNCTION public.preview_nursery_shift(uuid,uuid,bigint,date) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.preview_nursery_shift(uuid,uuid,bigint,date) TO authenticated;
REVOKE ALL ON FUNCTION public.delete_pond_record_entry(uuid,boolean,uuid,timestamp with time zone) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.delete_pond_record_entry(uuid,boolean,uuid,timestamp with time zone) TO authenticated;
REVOKE ALL ON FUNCTION public.record_daily_feed(uuid,date,uuid,numeric[],numeric) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.record_daily_feed(uuid,date,uuid,numeric[],numeric) TO authenticated;
REVOKE ALL ON FUNCTION public.create_pond_with_boundary_location(jsonb,numeric,numeric) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.create_pond_with_boundary_location(jsonb,numeric,numeric) TO authenticated;
REVOKE ALL ON FUNCTION public.save_farmer_report_selection_with_filters(uuid,text,uuid[],jsonb,uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.save_farmer_report_selection_with_filters(uuid,text,uuid[],jsonb,uuid) TO authenticated;
REVOKE ALL ON FUNCTION public.visible_pond_activity_value(jsonb,boolean,boolean,boolean,text) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.append_store_activity(text,uuid,text,timestamp with time zone,uuid,text) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.delete_daily_report_observation(uuid,text,uuid,timestamp with time zone) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.delete_daily_report_observation(uuid,text,uuid,timestamp with time zone) TO authenticated;
REVOKE ALL ON FUNCTION public.set_store_purchase_blocked(uuid,uuid,uuid,boolean,bigint) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.set_store_purchase_blocked(uuid,uuid,uuid,boolean,bigint) TO authenticated;
REVOKE ALL ON FUNCTION public.resolve_legacy_pond_record_crop(uuid,date,timestamp with time zone,boolean) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.publish_harvest_opportunity(uuid,numeric,numeric,date,text,uuid[]) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.publish_harvest_opportunity(uuid,numeric,numeric,date,text,uuid[]) TO authenticated;
REVOKE ALL ON FUNCTION public.remove_inventory_stock_dated(uuid,uuid,uuid,numeric,text,date) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.remove_inventory_stock_dated(uuid,uuid,uuid,numeric,text,date) TO authenticated;
REVOKE ALL ON FUNCTION public.community_edit_post(uuid,uuid,text,integer,text,text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.community_edit_post(uuid,uuid,text,integer,text,text) TO authenticated;
REVOKE ALL ON FUNCTION public.remove_store_pl_record(uuid,uuid,date,bigint,numeric,numeric) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.remove_store_pl_record(uuid,uuid,date,bigint,numeric,numeric) TO authenticated;
REVOKE ALL ON FUNCTION public.save_safety_event(uuid,text,text,text[],text[],boolean,integer) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.save_safety_event(uuid,text,text,text[],text[],boolean,integer) TO authenticated;
REVOKE ALL ON FUNCTION public.shift_store_stock_snapshots(uuid,timestamp with time zone,bigint,numeric,boolean) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.edit_pond_details(uuid,text,numeric,text,numeric,text,text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.edit_pond_details(uuid,text,numeric,text,numeric,text,text) TO authenticated;
REVOKE ALL ON FUNCTION public.save_sampling_observation(uuid,uuid,date,numeric,text,timestamp with time zone) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.save_sampling_observation(uuid,uuid,date,numeric,text,timestamp with time zone) TO authenticated;
REVOKE ALL ON FUNCTION public.shift_nursery_crop(uuid,uuid,uuid,jsonb,bigint,date) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.shift_nursery_crop(uuid,uuid,uuid,jsonb,bigint,date) TO authenticated;
REVOKE ALL ON FUNCTION public.create_buyer_deal(uuid,uuid,numeric,numeric,payment_type,text) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.edit_inventory_removal(uuid,uuid,uuid,numeric,text,date,bigint) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.edit_inventory_removal(uuid,uuid,uuid,numeric,text,date,bigint) TO authenticated;
REVOKE ALL ON FUNCTION public.record_feed(uuid,date,integer,uuid,numeric,text,uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.record_feed(uuid,date,integer,uuid,numeric,text,uuid) TO authenticated;
REVOKE ALL ON FUNCTION public.save_named_feed_record(uuid,date,text,numeric[],numeric,time without time zone,text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.save_named_feed_record(uuid,date,text,numeric[],numeric,time without time zone,text) TO authenticated;
REVOKE ALL ON FUNCTION public.record_pond_stocking(uuid,uuid,text,species,bigint,bigint,date,uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.record_pond_stocking(uuid,uuid,text,species,bigint,bigint,date,uuid) TO authenticated;
REVOKE ALL ON FUNCTION public.create_farm_invitation(uuid,text,member_role,uuid[],text,boolean,boolean) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.create_farm_invitation(uuid,text,member_role,uuid[],text,boolean,boolean) TO authenticated;
REVOKE ALL ON FUNCTION public.edit_pond_details_with_boundary_location(uuid,text,numeric,text,numeric,text,text,jsonb) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.edit_pond_details_with_boundary_location(uuid,text,numeric,text,numeric,text,text,jsonb) TO authenticated;
REVOKE ALL ON FUNCTION public.save_store_pl_record(uuid,uuid,date,boolean,bigint,bigint,numeric,numeric,numeric) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.save_store_pl_record(uuid,uuid,date,boolean,bigint,bigint,numeric,numeric,numeric) TO authenticated;
REVOKE ALL ON FUNCTION public.edit_inventory_purchase(uuid,uuid,uuid,numeric,text,numeric,date,bigint,jsonb) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.edit_inventory_purchase(uuid,uuid,uuid,numeric,text,numeric,date,bigint,jsonb) TO authenticated;
REVOKE ALL ON FUNCTION public.submit_review(review_subject_type,uuid,text,uuid,integer,text,jsonb) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.submit_review(review_subject_type,uuid,text,uuid,integer,text,jsonb) TO authenticated;
REVOKE ALL ON FUNCTION public.save_daily_feed_record(uuid,date,uuid,numeric[],numeric,time without time zone,boolean,text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.save_daily_feed_record(uuid,date,uuid,numeric[],numeric,time without time zone,boolean,text) TO authenticated;
REVOKE ALL ON FUNCTION public.create_pond_cycle(uuid,uuid,bigint,date,date,integer,text,species,numeric) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.create_pond_cycle(uuid,uuid,bigint,date,date,integer,text,species,numeric) TO authenticated;
REVOKE ALL ON FUNCTION public.save_inventory_feed_record(uuid,date,uuid,numeric[],numeric,time without time zone,text,uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.save_inventory_feed_record(uuid,date,uuid,numeric[],numeric,time without time zone,text,uuid) TO authenticated;
REVOKE ALL ON FUNCTION public.edit_store_pl_record(uuid,uuid,uuid,date,bigint,bigint,numeric,numeric,numeric,bigint) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.edit_store_pl_record(uuid,uuid,uuid,date,bigint,bigint,numeric,numeric,numeric,bigint) TO authenticated;
REVOKE ALL ON FUNCTION public.save_manual_feed_record(uuid,date,text,integer,numeric,numeric[],numeric,time without time zone,text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.save_manual_feed_record(uuid,date,text,integer,numeric,numeric[],numeric,time without time zone,text) TO authenticated;
REVOKE ALL ON FUNCTION public.request_seed_purchase(uuid,uuid,species,bigint,bigint,numeric,text,date,text,uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.request_seed_purchase(uuid,uuid,species,bigint,bigint,numeric,text,date,text,uuid) TO authenticated;
REVOKE ALL ON FUNCTION public.add_inventory_purchase(uuid,uuid,text,text,text,integer,numeric,text,numeric,text,numeric) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.add_inventory_purchase(uuid,uuid,text,text,text,integer,numeric,text,numeric,text,numeric) TO authenticated;
REVOKE ALL ON FUNCTION public.save_daily_feed_record(uuid,uuid,numeric[],numeric,time without time zone,boolean,text,date,date) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.save_daily_feed_record(uuid,uuid,numeric[],numeric,time without time zone,boolean,text,date,date) TO authenticated;
REVOKE ALL ON FUNCTION public.submit_buyer_join_request(text,text,text,text,text,text,boolean,boolean,text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.submit_buyer_join_request(text,text,text,text,text,text,boolean,boolean,text) TO authenticated;
REVOKE ALL ON FUNCTION public.edit_pond_details_with_location(uuid,text,numeric,text,numeric,text,text,double precision,double precision) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.edit_pond_details_with_location(uuid,text,numeric,text,numeric,text,text,double precision,double precision) TO authenticated;
REVOKE ALL ON FUNCTION public.start_pond_cycle(uuid,uuid,bigint,date,date,integer,text,species,numeric,boolean) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.start_pond_cycle(uuid,uuid,bigint,date,date,integer,text,species,numeric,boolean) TO authenticated;
REVOKE ALL ON FUNCTION public.submit_hatchery_join_request(text,text,text,text,text,text,boolean,boolean,text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.submit_hatchery_join_request(text,text,text,text,text,text,boolean,boolean,text) TO authenticated;
REVOKE ALL ON FUNCTION public.edit_running_pond_cycle(uuid,uuid,uuid,bigint,date,date,integer,text,species,numeric) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.edit_running_pond_cycle(uuid,uuid,uuid,bigint,date,date,integer,text,species,numeric) TO authenticated;
REVOKE ALL ON FUNCTION public.shift_nursery_crop_with_measurements(uuid,uuid,uuid,bigint,date,numeric,numeric,text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.shift_nursery_crop_with_measurements(uuid,uuid,uuid,bigint,date,numeric,numeric,text) TO authenticated;
REVOKE ALL ON FUNCTION public.start_pond_crop(uuid,uuid,bigint,date,date,integer,text,species,numeric,boolean,text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.start_pond_crop(uuid,uuid,bigint,date,date,integer,text,species,numeric,boolean,text) TO authenticated;
REVOKE ALL ON FUNCTION public.add_store_purchase(uuid,uuid,text,text,text,integer,numeric,text,numeric,text,numeric,text,date) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.add_store_purchase(uuid,uuid,text,text,text,integer,numeric,text,numeric,text,numeric,text,date) TO authenticated;
REVOKE ALL ON FUNCTION public.create_seed_agreement(uuid,species,date,bigint,bigint,numeric,text,integer,bigint,text,text) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.add_store_purchase_with_notice(uuid,uuid,text,text,text,integer,numeric,text,numeric,text,numeric,text,date) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.add_store_purchase_with_notice(uuid,uuid,text,text,text,integer,numeric,text,numeric,text,numeric,text,date) TO authenticated;
GRANT SELECT ON TABLE public.harvests TO authenticated;
GRANT SELECT ON TABLE public.seed_pond_allocations TO authenticated;
GRANT SELECT,INSERT ON TABLE public.farm_members TO authenticated;
GRANT UPDATE(role) ON TABLE public.farm_members TO authenticated;
GRANT UPDATE(can_view_financials) ON TABLE public.farm_members TO authenticated;
GRANT UPDATE(can_view_market) ON TABLE public.farm_members TO authenticated;
GRANT UPDATE(status) ON TABLE public.farm_members TO authenticated;
GRANT UPDATE(default_permission_level) ON TABLE public.farm_members TO authenticated;
GRANT SELECT ON TABLE public.seed_agreements TO authenticated;
GRANT SELECT ON TABLE public.buyer_deals TO authenticated;
GRANT SELECT ON TABLE public.farm_invitations TO authenticated;
GRANT SELECT,INSERT ON TABLE public.ponds TO authenticated;
GRANT UPDATE(name) ON TABLE public.ponds TO authenticated;
GRANT UPDATE(notes) ON TABLE public.ponds TO authenticated;
GRANT UPDATE(boundary_geojson) ON TABLE public.ponds TO authenticated;
GRANT UPDATE(check_tray_count) ON TABLE public.ponds TO authenticated;
GRANT UPDATE(planned_total_seed) ON TABLE public.ponds TO authenticated;
GRANT UPDATE(planned_stocking_date) ON TABLE public.ponds TO authenticated;
GRANT UPDATE(hatchery_name) ON TABLE public.ponds TO authenticated;
GRANT UPDATE(pin_latitude) ON TABLE public.ponds TO authenticated;
GRANT UPDATE(pin_longitude) ON TABLE public.ponds TO authenticated;
GRANT UPDATE(map_boundary_geojson) ON TABLE public.ponds TO authenticated;
GRANT SELECT ON TABLE public.reviews TO authenticated;
GRANT SELECT ON TABLE public.pond_metric_snapshots TO authenticated;
GRANT SELECT(id) ON TABLE public.pond_feed_entries TO authenticated;
GRANT SELECT(pond_id) ON TABLE public.pond_feed_entries TO authenticated;
GRANT SELECT(feed_date) ON TABLE public.pond_feed_entries TO authenticated;
GRANT SELECT(session_number) ON TABLE public.pond_feed_entries TO authenticated;
GRANT SELECT(session_label) ON TABLE public.pond_feed_entries TO authenticated;
GRANT SELECT(feed_product_id) ON TABLE public.pond_feed_entries TO authenticated;
GRANT SELECT(quantity_kg) ON TABLE public.pond_feed_entries TO authenticated;
GRANT SELECT(entered_by) ON TABLE public.pond_feed_entries TO authenticated;
GRANT SELECT(created_at) ON TABLE public.pond_feed_entries TO authenticated;
GRANT SELECT(updated_at) ON TABLE public.pond_feed_entries TO authenticated;
GRANT SELECT(inventory_product_id) ON TABLE public.pond_feed_entries TO authenticated;
GRANT SELECT(crop_id) ON TABLE public.pond_feed_entries TO authenticated;
GRANT SELECT ON TABLE public.profiles TO authenticated;
GRANT UPDATE(full_name) ON TABLE public.profiles TO authenticated;
GRANT UPDATE(mobile) ON TABLE public.profiles TO authenticated;
GRANT UPDATE(preferred_language) ON TABLE public.profiles TO authenticated;
GRANT SELECT,INSERT,UPDATE ON TABLE public.application_catalog_items TO authenticated;
GRANT SELECT ON TABLE public.platform_settings TO authenticated;
GRANT SELECT ON TABLE public.audit_logs TO authenticated;
GRANT SELECT ON TABLE public.buyer_join_requests TO authenticated;
GRANT SELECT ON TABLE public.buyer_prices TO authenticated;
GRANT SELECT ON TABLE public.buyer_profiles TO authenticated;
GRANT UPDATE(company_name) ON TABLE public.buyer_profiles TO authenticated;
GRANT UPDATE(mobile) ON TABLE public.buyer_profiles TO authenticated;
GRANT UPDATE(location) ON TABLE public.buyer_profiles TO authenticated;
GRANT SELECT ON TABLE public.community_answers TO authenticated;
GRANT SELECT ON TABLE public.community_likes TO authenticated;
GRANT SELECT ON TABLE public.community_photos TO authenticated;
GRANT SELECT ON TABLE public.community_questions TO authenticated;
GRANT SELECT ON TABLE public.community_reports TO authenticated;
GRANT SELECT ON TABLE public.community_restrictions TO authenticated;
GRANT SELECT,INSERT ON TABLE public.count_samples TO authenticated;
GRANT UPDATE(pond_id) ON TABLE public.count_samples TO authenticated;
GRANT UPDATE(sample_date) ON TABLE public.count_samples TO authenticated;
GRANT UPDATE(count_value) ON TABLE public.count_samples TO authenticated;
GRANT UPDATE(notes) ON TABLE public.count_samples TO authenticated;
GRANT UPDATE(entered_by) ON TABLE public.count_samples TO authenticated;
GRANT SELECT ON TABLE public.reference_price_lists TO authenticated;
GRANT SELECT ON TABLE public.current_reference_price_lists TO authenticated;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE public.reference_shrimp_prices TO authenticated;
GRANT SELECT ON TABLE public.current_reference_shrimp_prices TO authenticated;
GRANT SELECT ON TABLE public.expert_answers TO authenticated;
GRANT INSERT(question_id) ON TABLE public.expert_answers TO authenticated;
GRANT INSERT(body) ON TABLE public.expert_answers TO authenticated;
GRANT SELECT ON TABLE public.expert_questions TO authenticated;
GRANT INSERT(title) ON TABLE public.expert_questions TO authenticated;
GRANT INSERT(body) ON TABLE public.expert_questions TO authenticated;
GRANT INSERT(topic) ON TABLE public.expert_questions TO authenticated;
GRANT SELECT,INSERT ON TABLE public.farm_member_pond_access TO authenticated;
GRANT UPDATE(permission_level) ON TABLE public.farm_member_pond_access TO authenticated;
GRANT SELECT ON TABLE public.farmer_report_selections TO authenticated;
GRANT SELECT,INSERT ON TABLE public.farms TO authenticated;
GRANT UPDATE(name) ON TABLE public.farms TO authenticated;
GRANT UPDATE(location_text) ON TABLE public.farms TO authenticated;
GRANT UPDATE(latitude) ON TABLE public.farms TO authenticated;
GRANT UPDATE(longitude) ON TABLE public.farms TO authenticated;
GRANT UPDATE(timezone) ON TABLE public.farms TO authenticated;
GRANT UPDATE(currency) ON TABLE public.farms TO authenticated;
GRANT UPDATE(archived_at) ON TABLE public.farms TO authenticated;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE public.feed_prices TO authenticated;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE public.feed_products TO authenticated;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE public.feed_rules TO authenticated;
GRANT SELECT ON TABLE public.growth_benchmark_days TO authenticated;
GRANT SELECT ON TABLE public.growth_benchmarks TO authenticated;
GRANT SELECT ON TABLE public.harvest_awards TO authenticated;
GRANT SELECT ON TABLE public.harvest_finalizations TO authenticated;
GRANT SELECT ON TABLE public.harvest_invites TO authenticated;
GRANT SELECT ON TABLE public.harvest_messages TO authenticated;
GRANT SELECT(id) ON TABLE public.harvest_opportunities TO authenticated;
GRANT SELECT(farm_name) ON TABLE public.harvest_opportunities TO authenticated;
GRANT SELECT(pond_name) ON TABLE public.harvest_opportunities TO authenticated;
GRANT SELECT(location) ON TABLE public.harvest_opportunities TO authenticated;
GRANT SELECT(species) ON TABLE public.harvest_opportunities TO authenticated;
GRANT SELECT(count_per_kg) ON TABLE public.harvest_opportunities TO authenticated;
GRANT SELECT(estimated_biomass_kg) ON TABLE public.harvest_opportunities TO authenticated;
GRANT SELECT(harvest_date) ON TABLE public.harvest_opportunities TO authenticated;
GRANT SELECT(details) ON TABLE public.harvest_opportunities TO authenticated;
GRANT SELECT(status) ON TABLE public.harvest_opportunities TO authenticated;
GRANT SELECT(winning_price_per_kg) ON TABLE public.harvest_opportunities TO authenticated;
GRANT SELECT(created_at) ON TABLE public.harvest_opportunities TO authenticated;
GRANT SELECT(closed_at) ON TABLE public.harvest_opportunities TO authenticated;
GRANT SELECT ON TABLE public.harvest_submissions TO authenticated;
GRANT SELECT ON TABLE public.hatchery_join_requests TO authenticated;
GRANT SELECT ON TABLE public.hatchery_profiles TO authenticated;
GRANT UPDATE(company_name) ON TABLE public.hatchery_profiles TO authenticated;
GRANT UPDATE(mobile) ON TABLE public.hatchery_profiles TO authenticated;
GRANT UPDATE(location) ON TABLE public.hatchery_profiles TO authenticated;
GRANT SELECT,INSERT,UPDATE ON TABLE public.hatchery_species_availability TO authenticated;
GRANT SELECT ON TABLE public.inventory_allocations TO authenticated;
GRANT SELECT ON TABLE public.inventory_products TO authenticated;
GRANT SELECT ON TABLE public.inventory_receipts TO authenticated;
GRANT SELECT ON TABLE public.inventory_removal_allocations TO authenticated;
GRANT SELECT ON TABLE public.inventory_removals TO authenticated;
GRANT SELECT ON TABLE public.inventory_stock_totals TO authenticated;
GRANT SELECT ON TABLE public.inventory_usage TO authenticated;
GRANT SELECT,INSERT,UPDATE ON TABLE public.manual_expenses TO authenticated;
GRANT SELECT,UPDATE ON TABLE public.notifications TO authenticated;
GRANT SELECT,INSERT ON TABLE public.pond_application_entries TO authenticated;
GRANT UPDATE(application_date) ON TABLE public.pond_application_entries TO authenticated;
GRANT UPDATE(catalog_item_id) ON TABLE public.pond_application_entries TO authenticated;
GRANT UPDATE(display_name_snapshot) ON TABLE public.pond_application_entries TO authenticated;
GRANT UPDATE(quantity) ON TABLE public.pond_application_entries TO authenticated;
GRANT UPDATE(unit) ON TABLE public.pond_application_entries TO authenticated;
GRANT UPDATE(amount) ON TABLE public.pond_application_entries TO authenticated;
GRANT UPDATE(entered_by) ON TABLE public.pond_application_entries TO authenticated;
GRANT UPDATE(treatment_date) ON TABLE public.pond_application_entries TO authenticated;
GRANT UPDATE(product_type) ON TABLE public.pond_application_entries TO authenticated;
GRANT SELECT ON TABLE public.pond_crop_cycles TO authenticated;
GRANT SELECT,INSERT ON TABLE public.pond_feed_day_details TO authenticated;
GRANT UPDATE(pond_id) ON TABLE public.pond_feed_day_details TO authenticated;
GRANT UPDATE(feed_date) ON TABLE public.pond_feed_day_details TO authenticated;
GRANT UPDATE(feeding_time) ON TABLE public.pond_feed_day_details TO authenticated;
GRANT UPDATE(fasting) ON TABLE public.pond_feed_day_details TO authenticated;
GRANT UPDATE(notes) ON TABLE public.pond_feed_day_details TO authenticated;
GRANT UPDATE(entered_by) ON TABLE public.pond_feed_day_details TO authenticated;
GRANT SELECT ON TABLE public.pond_growth_observations TO authenticated;
GRANT SELECT,INSERT ON TABLE public.pond_harvest_records TO authenticated;
GRANT SELECT ON TABLE public.pond_nursery_transfer_allocations TO authenticated;
GRANT SELECT ON TABLE public.pond_nursery_transfers TO authenticated;
GRANT SELECT ON TABLE public.pond_preparations TO authenticated;
GRANT SELECT ON TABLE public.pond_seed_stockings TO authenticated;
GRANT SELECT,INSERT ON TABLE public.pond_tray_checks TO authenticated;
GRANT SELECT,INSERT ON TABLE public.pond_vibrio_reports TO authenticated;
GRANT SELECT,INSERT ON TABLE public.pond_water_reports TO authenticated;
GRANT SELECT ON TABLE public.safety_events TO authenticated;
GRANT SELECT(id) ON TABLE public.store_pl_records TO authenticated;
GRANT SELECT(farm_id) ON TABLE public.store_pl_records TO authenticated;
GRANT SELECT(record_date) ON TABLE public.store_pl_records TO authenticated;
GRANT SELECT(removing) ON TABLE public.store_pl_records TO authenticated;
GRANT SELECT(purchased_pl) ON TABLE public.store_pl_records TO authenticated;
GRANT SELECT(bonus_pl) ON TABLE public.store_pl_records TO authenticated;
GRANT SELECT(total_pl) ON TABLE public.store_pl_records TO authenticated;
GRANT SELECT(entered_by) ON TABLE public.store_pl_records TO authenticated;
GRANT SELECT(created_at) ON TABLE public.store_pl_records TO authenticated;
DROP POLICY IF EXISTS "reviews_read" ON "public"."reviews";
CREATE POLICY "reviews_read" ON "public"."reviews" AS PERMISSIVE FOR SELECT TO "authenticated" USING (((status = 'PUBLISHED'::review_status) OR (reviewer_user_id = auth.uid()) OR is_platform_admin()));
DROP POLICY IF EXISTS "farms_owner_insert" ON "public"."farms";
CREATE POLICY "farms_owner_insert" ON "public"."farms" AS PERMISSIVE FOR INSERT TO "authenticated" WITH CHECK ((owner_user_id = auth.uid()));
DROP POLICY IF EXISTS "farms_owner_update" ON "public"."farms";
CREATE POLICY "farms_owner_update" ON "public"."farms" AS PERMISSIVE FOR UPDATE TO "authenticated" USING (((owner_user_id = auth.uid()) OR is_platform_admin()));
DROP POLICY IF EXISTS "ponds_owner_insert" ON "public"."ponds";
CREATE POLICY "ponds_owner_insert" ON "public"."ponds" AS PERMISSIVE FOR INSERT TO "authenticated" WITH CHECK ((has_app_data_access() AND (created_by = auth.uid()) AND (EXISTS ( SELECT 1
   FROM farms f
  WHERE ((f.id = ponds.farm_id) AND (f.owner_user_id = auth.uid()) AND (f.archived_at IS NULL))))));
DROP POLICY IF EXISTS "farms_member_select" ON "public"."farms";
CREATE POLICY "farms_member_select" ON "public"."farms" AS PERMISSIVE FOR SELECT TO "authenticated" USING ((is_farm_member(id) OR is_platform_admin()));
DROP POLICY IF EXISTS "ponds_member_select" ON "public"."ponds";
CREATE POLICY "ponds_member_select" ON "public"."ponds" AS PERMISSIVE FOR SELECT TO "authenticated" USING ((can_access_pond(id) OR is_platform_admin()));
DROP POLICY IF EXISTS "ponds_member_update" ON "public"."ponds";
CREATE POLICY "ponds_member_update" ON "public"."ponds" AS PERMISSIVE FOR UPDATE TO "authenticated" USING ((can_write_pond(id) OR is_platform_admin()));
DROP POLICY IF EXISTS "safety_read" ON "public"."safety_events";
CREATE POLICY "safety_read" ON "public"."safety_events" AS PERMISSIVE FOR SELECT TO "authenticated" USING ((is_platform_admin() OR (published AND has_app_data_access() AND (EXISTS ( SELECT 1
   FROM profiles
  WHERE ((profiles.id = auth.uid()) AND (profiles.status = 'ACTIVE'::text)))))));
DROP POLICY IF EXISTS "buyers_read" ON "public"."buyer_profiles";
CREATE POLICY "buyers_read" ON "public"."buyer_profiles" AS PERMISSIVE FOR SELECT TO "authenticated" USING (((user_id = auth.uid()) OR is_platform_admin()));
DROP POLICY IF EXISTS "technician_exclusion" ON "public"."farms";
CREATE POLICY "technician_exclusion" ON "public"."farms" AS RESTRICTIVE FOR ALL TO "authenticated" USING (has_app_data_access()) WITH CHECK (has_app_data_access());
DROP POLICY IF EXISTS "feed_rules_read" ON "public"."feed_rules";
CREATE POLICY "feed_rules_read" ON "public"."feed_rules" AS PERMISSIVE FOR SELECT TO "authenticated" USING (true);
DROP POLICY IF EXISTS "crop_read" ON "public"."pond_crop_cycles";
CREATE POLICY "crop_read" ON "public"."pond_crop_cycles" AS PERMISSIVE FOR SELECT TO "authenticated" USING ((can_access_pond(pond_id) OR is_platform_admin()));
DROP POLICY IF EXISTS "audit_admin_read" ON "public"."audit_logs";
CREATE POLICY "audit_admin_read" ON "public"."audit_logs" AS PERMISSIVE FOR SELECT TO "authenticated" USING (is_platform_admin());
DROP POLICY IF EXISTS "answers_read" ON "public"."expert_answers";
CREATE POLICY "answers_read" ON "public"."expert_answers" AS PERMISSIVE FOR SELECT TO "authenticated" USING ((EXISTS ( SELECT 1
   FROM expert_questions q
  WHERE (q.id = expert_answers.question_id))));
DROP POLICY IF EXISTS "feed_rules_admin" ON "public"."feed_rules";
CREATE POLICY "feed_rules_admin" ON "public"."feed_rules" AS PERMISSIVE FOR ALL TO "authenticated" USING (is_platform_admin()) WITH CHECK (is_platform_admin());
DROP POLICY IF EXISTS "invite_read" ON "public"."harvest_invites";
CREATE POLICY "invite_read" ON "public"."harvest_invites" AS PERMISSIVE FOR SELECT TO "authenticated" USING ((is_platform_admin() OR is_approved_buyer(buyer_id)));
DROP POLICY IF EXISTS "quick_read" ON "public"."pond_tray_checks";
CREATE POLICY "quick_read" ON "public"."pond_tray_checks" AS PERMISSIVE FOR SELECT TO "authenticated" USING ((can_access_pond(pond_id) OR is_platform_admin()));
DROP POLICY IF EXISTS "feed_prices_read" ON "public"."feed_prices";
CREATE POLICY "feed_prices_read" ON "public"."feed_prices" AS PERMISSIVE FOR SELECT TO "authenticated" USING (true);
DROP POLICY IF EXISTS "reviews_owner_update" ON "public"."reviews";
CREATE POLICY "reviews_owner_update" ON "public"."reviews" AS PERMISSIVE FOR UPDATE TO "authenticated" USING (((reviewer_user_id = auth.uid()) OR is_platform_admin()));
DROP POLICY IF EXISTS "technician_exclusion" ON "public"."reviews";
CREATE POLICY "technician_exclusion" ON "public"."reviews" AS RESTRICTIVE FOR ALL TO "authenticated" USING (has_app_data_access()) WITH CHECK (has_app_data_access());
DROP POLICY IF EXISTS "answers_create" ON "public"."expert_answers";
CREATE POLICY "answers_create" ON "public"."expert_answers" AS PERMISSIVE FOR INSERT TO "authenticated" WITH CHECK (((author_id = auth.uid()) AND is_expert_staff()));
DROP POLICY IF EXISTS "feed_prices_admin" ON "public"."feed_prices";
CREATE POLICY "feed_prices_admin" ON "public"."feed_prices" AS PERMISSIVE FOR ALL TO "authenticated" USING (is_platform_admin()) WITH CHECK (is_platform_admin());
DROP POLICY IF EXISTS "message_read" ON "public"."harvest_messages";
CREATE POLICY "message_read" ON "public"."harvest_messages" AS PERMISSIVE FOR SELECT TO "authenticated" USING ((is_platform_admin() OR (EXISTS ( SELECT 1
   FROM harvest_invites i
  WHERE ((i.id = harvest_messages.invite_id) AND is_approved_buyer(i.buyer_id))))));
DROP POLICY IF EXISTS "harvest_participants" ON "public"."harvests";
CREATE POLICY "harvest_participants" ON "public"."harvests" AS PERMISSIVE FOR SELECT TO "authenticated" USING (((EXISTS ( SELECT 1
   FROM buyer_deals d
  WHERE ((d.id = harvests.deal_id) AND ((d.farmer_user_id = auth.uid()) OR (EXISTS ( SELECT 1
           FROM buyer_profiles b
          WHERE ((b.id = d.buyer_id) AND (b.user_id = auth.uid())))))))) OR is_platform_admin()));
DROP POLICY IF EXISTS "technician_exclusion" ON "public"."harvests";
CREATE POLICY "technician_exclusion" ON "public"."harvests" AS RESTRICTIVE FOR ALL TO "authenticated" USING (has_app_data_access()) WITH CHECK (has_app_data_access());
DROP POLICY IF EXISTS "quick_insert" ON "public"."pond_tray_checks";
CREATE POLICY "quick_insert" ON "public"."pond_tray_checks" AS PERMISSIVE FOR INSERT TO "authenticated" WITH CHECK ((can_write_pond(pond_id) AND (entered_by = auth.uid())));
DROP POLICY IF EXISTS "quick_read" ON "public"."pond_water_reports";
CREATE POLICY "quick_read" ON "public"."pond_water_reports" AS PERMISSIVE FOR SELECT TO "authenticated" USING ((can_access_pond(pond_id) OR is_platform_admin()));
DROP POLICY IF EXISTS "profiles_self_select" ON "public"."profiles";
CREATE POLICY "profiles_self_select" ON "public"."profiles" AS PERMISSIVE FOR SELECT TO "authenticated" USING (((id = auth.uid()) OR is_platform_admin()));
DROP POLICY IF EXISTS "profiles_self_update" ON "public"."profiles";
CREATE POLICY "profiles_self_update" ON "public"."profiles" AS PERMISSIVE FOR UPDATE TO "authenticated" USING ((id = auth.uid())) WITH CHECK ((id = auth.uid()));
DROP POLICY IF EXISTS "community_photo_read" ON "storage"."objects";
CREATE POLICY "community_photo_read" ON "storage"."objects" AS PERMISSIVE FOR SELECT TO "authenticated" USING (((bucket_id = 'community-photos'::text) AND community_photo_visible(name)));
DROP POLICY IF EXISTS "technician_exclusion" ON "storage"."objects";
CREATE POLICY "technician_exclusion" ON "storage"."objects" AS RESTRICTIVE FOR ALL TO "authenticated" USING ((has_app_data_access() OR (bucket_id = 'community-photos'::text))) WITH CHECK ((has_app_data_access() OR (bucket_id = 'community-photos'::text)));
DROP POLICY IF EXISTS "deals_participants" ON "public"."buyer_deals";
CREATE POLICY "deals_participants" ON "public"."buyer_deals" AS PERMISSIVE FOR SELECT TO "authenticated" USING (((farmer_user_id = auth.uid()) OR (EXISTS ( SELECT 1
   FROM buyer_profiles b
  WHERE ((b.id = buyer_deals.buyer_id) AND (b.user_id = auth.uid())))) OR is_platform_admin()));
DROP POLICY IF EXISTS "questions_read" ON "public"."expert_questions";
CREATE POLICY "questions_read" ON "public"."expert_questions" AS PERMISSIVE FOR SELECT TO "authenticated" USING ((is_expert_staff() OR ((author_id = auth.uid()) AND (EXISTS ( SELECT 1
   FROM profiles
  WHERE ((profiles.id = auth.uid()) AND (profiles.status = 'ACTIVE'::text)))))));
DROP POLICY IF EXISTS "technician_exclusion" ON "public"."feed_rules";
CREATE POLICY "technician_exclusion" ON "public"."feed_rules" AS RESTRICTIVE FOR ALL TO "authenticated" USING (has_app_data_access()) WITH CHECK (has_app_data_access());
DROP POLICY IF EXISTS "award_admin_read" ON "public"."harvest_awards";
CREATE POLICY "award_admin_read" ON "public"."harvest_awards" AS PERMISSIVE FOR SELECT TO "authenticated" USING (is_platform_admin());
DROP POLICY IF EXISTS "quick_read" ON "public"."pond_harvest_records";
CREATE POLICY "quick_read" ON "public"."pond_harvest_records" AS PERMISSIVE FOR SELECT TO "authenticated" USING ((can_access_pond(pond_id) OR is_platform_admin()));
DROP POLICY IF EXISTS "vibrio_read" ON "public"."pond_vibrio_reports";
CREATE POLICY "vibrio_read" ON "public"."pond_vibrio_reports" AS PERMISSIVE FOR SELECT TO "authenticated" USING ((can_access_pond(pond_id) OR is_platform_admin()));
DROP POLICY IF EXISTS "quick_insert" ON "public"."pond_water_reports";
CREATE POLICY "quick_insert" ON "public"."pond_water_reports" AS PERMISSIVE FOR INSERT TO "authenticated" WITH CHECK ((can_write_pond(pond_id) AND (entered_by = auth.uid())));
DROP POLICY IF EXISTS "community_photo_upload" ON "storage"."objects";
CREATE POLICY "community_photo_upload" ON "storage"."objects" AS PERMISSIVE FOR INSERT TO "authenticated" WITH CHECK (((bucket_id = 'community-photos'::text) AND community_can_post() AND (name ~ (('^'::text || (auth.uid())::text) || '/[0-9a-f-]{36}\.(jpg|png|webp)$'::text))));
DROP POLICY IF EXISTS "technician_exclusion" ON "public"."buyer_deals";
CREATE POLICY "technician_exclusion" ON "public"."buyer_deals" AS RESTRICTIVE FOR ALL TO "authenticated" USING (has_app_data_access()) WITH CHECK (has_app_data_access());
DROP POLICY IF EXISTS "members_owner_write" ON "public"."farm_members";
CREATE POLICY "members_owner_write" ON "public"."farm_members" AS PERMISSIVE FOR ALL TO "authenticated" USING (((EXISTS ( SELECT 1
   FROM farms f
  WHERE ((f.id = farm_members.farm_id) AND (f.owner_user_id = auth.uid())))) OR is_platform_admin())) WITH CHECK (((EXISTS ( SELECT 1
   FROM farms f
  WHERE ((f.id = farm_members.farm_id) AND (f.owner_user_id = auth.uid())))) OR is_platform_admin()));
DROP POLICY IF EXISTS "technician_exclusion" ON "public"."feed_prices";
CREATE POLICY "technician_exclusion" ON "public"."feed_prices" AS RESTRICTIVE FOR ALL TO "authenticated" USING (has_app_data_access()) WITH CHECK (has_app_data_access());
DROP POLICY IF EXISTS "feed_products_read" ON "public"."feed_products";
CREATE POLICY "feed_products_read" ON "public"."feed_products" AS PERMISSIVE FOR SELECT TO "authenticated" USING ((is_platform_admin() OR can_read_farm_feed_product(id)));
DROP POLICY IF EXISTS "notifications_self" ON "public"."notifications";
CREATE POLICY "notifications_self" ON "public"."notifications" AS PERMISSIVE FOR SELECT TO "authenticated" USING (((user_id = auth.uid()) OR is_platform_admin()));
DROP POLICY IF EXISTS "community_photo_cleanup" ON "storage"."objects";
CREATE POLICY "community_photo_cleanup" ON "storage"."objects" AS PERMISSIVE FOR DELETE TO "authenticated" USING (((bucket_id = 'community-photos'::text) AND community_member() AND (split_part(name, '/'::text, 1) = (auth.uid())::text) AND community_photo_unattached(name)));
DROP POLICY IF EXISTS "buyer_prices_private" ON "public"."buyer_prices";
CREATE POLICY "buyer_prices_private" ON "public"."buyer_prices" AS PERMISSIVE FOR SELECT TO "authenticated" USING ((is_platform_admin() OR (EXISTS ( SELECT 1
   FROM buyer_profiles b
  WHERE ((b.id = buyer_prices.buyer_id) AND (b.user_id = auth.uid()) AND (b.verification_status = 'VERIFIED'::verification_status))))));
DROP POLICY IF EXISTS "technician_exclusion" ON "public"."buyer_prices";
CREATE POLICY "technician_exclusion" ON "public"."buyer_prices" AS RESTRICTIVE FOR ALL TO "authenticated" USING (has_app_data_access()) WITH CHECK (has_app_data_access());
DROP POLICY IF EXISTS "questions_create" ON "public"."expert_questions";
CREATE POLICY "questions_create" ON "public"."expert_questions" AS PERMISSIVE FOR INSERT TO "authenticated" WITH CHECK (((author_id = auth.uid()) AND (EXISTS ( SELECT 1
   FROM profiles
  WHERE ((profiles.id = auth.uid()) AND (profiles.status = 'ACTIVE'::text) AND (profiles.user_type = ANY (ARRAY['FARMER'::user_type, 'BUYER'::user_type, 'HATCHERY'::user_type])))))));
DROP POLICY IF EXISTS "feed_products_admin" ON "public"."feed_products";
CREATE POLICY "feed_products_admin" ON "public"."feed_products" AS PERMISSIVE FOR ALL TO "authenticated" USING (is_platform_admin()) WITH CHECK (is_platform_admin());
DROP POLICY IF EXISTS "hatcheries_read" ON "public"."hatchery_profiles";
CREATE POLICY "hatcheries_read" ON "public"."hatchery_profiles" AS PERMISSIVE FOR SELECT TO "authenticated" USING ((((verification_status = 'VERIFIED'::verification_status) AND can_view_marketplace()) OR (user_id = auth.uid()) OR is_platform_admin()));
DROP POLICY IF EXISTS "quick_insert" ON "public"."pond_harvest_records";
CREATE POLICY "quick_insert" ON "public"."pond_harvest_records" AS PERMISSIVE FOR INSERT TO "authenticated" WITH CHECK ((can_write_pond(pond_id) AND (entered_by = auth.uid())));
DROP POLICY IF EXISTS "stocking_read" ON "public"."pond_seed_stockings";
CREATE POLICY "stocking_read" ON "public"."pond_seed_stockings" AS PERMISSIVE FOR SELECT TO "authenticated" USING ((can_access_pond(pond_id) OR is_platform_admin() OR (EXISTS ( SELECT 1
   FROM (seed_agreements a
     JOIN hatchery_profiles h ON ((h.id = a.hatchery_id)))
  WHERE ((a.id = pond_seed_stockings.seed_agreement_id) AND (h.user_id = auth.uid()))))));
DROP POLICY IF EXISTS "vibrio_insert" ON "public"."pond_vibrio_reports";
CREATE POLICY "vibrio_insert" ON "public"."pond_vibrio_reports" AS PERMISSIVE FOR INSERT TO "authenticated" WITH CHECK ((can_write_pond(pond_id) AND (entered_by = auth.uid())));
DROP POLICY IF EXISTS "seed_participants" ON "public"."seed_agreements";
CREATE POLICY "seed_participants" ON "public"."seed_agreements" AS PERMISSIVE FOR SELECT TO "authenticated" USING (((farmer_user_id = auth.uid()) OR (EXISTS ( SELECT 1
   FROM hatchery_profiles h
  WHERE ((h.id = seed_agreements.hatchery_id) AND (h.user_id = auth.uid())))) OR is_platform_admin()));
DROP POLICY IF EXISTS "counts_member_insert" ON "public"."count_samples";
CREATE POLICY "counts_member_insert" ON "public"."count_samples" AS PERMISSIVE FOR INSERT TO "authenticated" WITH CHECK ((can_write_pond(pond_id) AND (entered_by = auth.uid())));
DROP POLICY IF EXISTS "counts_member_select" ON "public"."count_samples";
CREATE POLICY "counts_member_select" ON "public"."count_samples" AS PERMISSIVE FOR SELECT TO "authenticated" USING ((can_access_pond(pond_id) OR is_platform_admin()));
DROP POLICY IF EXISTS "counts_member_update" ON "public"."count_samples";
CREATE POLICY "counts_member_update" ON "public"."count_samples" AS PERMISSIVE FOR UPDATE TO "authenticated" USING (can_write_pond(pond_id)) WITH CHECK ((can_write_pond(pond_id) AND (entered_by = auth.uid())));
DROP POLICY IF EXISTS "members_member_select" ON "public"."farm_members";
CREATE POLICY "members_member_select" ON "public"."farm_members" AS PERMISSIVE FOR SELECT TO "authenticated" USING ((is_farm_member(farm_id) OR is_platform_admin()));
DROP POLICY IF EXISTS "technician_exclusion" ON "public"."feed_products";
CREATE POLICY "technician_exclusion" ON "public"."feed_products" AS RESTRICTIVE FOR ALL TO "authenticated" USING (has_app_data_access()) WITH CHECK (has_app_data_access());
DROP POLICY IF EXISTS "technician_exclusion" ON "public"."notifications";
CREATE POLICY "technician_exclusion" ON "public"."notifications" AS RESTRICTIVE FOR ALL TO "authenticated" USING (has_app_data_access()) WITH CHECK (has_app_data_access());
DROP POLICY IF EXISTS "preparation_read" ON "public"."pond_preparations";
CREATE POLICY "preparation_read" ON "public"."pond_preparations" AS PERMISSIVE FOR SELECT TO "authenticated" USING (can_access_pond(pond_id));
DROP POLICY IF EXISTS "buyer_contact_update" ON "public"."buyer_profiles";
CREATE POLICY "buyer_contact_update" ON "public"."buyer_profiles" AS PERMISSIVE FOR UPDATE TO "authenticated" USING (((user_id = auth.uid()) AND (verification_status = 'VERIFIED'::verification_status))) WITH CHECK (((user_id = auth.uid()) AND (verification_status = 'VERIFIED'::verification_status)));
DROP POLICY IF EXISTS "technician_exclusion" ON "public"."buyer_profiles";
CREATE POLICY "technician_exclusion" ON "public"."buyer_profiles" AS RESTRICTIVE FOR ALL TO "authenticated" USING (has_app_data_access()) WITH CHECK (has_app_data_access());
DROP POLICY IF EXISTS "feed_day_read" ON "public"."pond_feed_day_details";
CREATE POLICY "feed_day_read" ON "public"."pond_feed_day_details" AS PERMISSIVE FOR SELECT TO "authenticated" USING ((can_access_pond(pond_id) OR is_platform_admin()));
DROP POLICY IF EXISTS "community_likes_read" ON "public"."community_likes";
CREATE POLICY "community_likes_read" ON "public"."community_likes" AS PERMISSIVE FOR SELECT TO "authenticated" USING ((community_member() AND (EXISTS ( SELECT 1
   FROM community_questions q
  WHERE (q.id = community_likes.question_id)))));
DROP POLICY IF EXISTS "inventory_usage_read" ON "public"."inventory_usage";
CREATE POLICY "inventory_usage_read" ON "public"."inventory_usage" AS PERMISSIVE FOR SELECT TO "authenticated" USING (can_view_pond_financials(pond_id));
DROP POLICY IF EXISTS "feed_member_select" ON "public"."pond_feed_entries";
CREATE POLICY "feed_member_select" ON "public"."pond_feed_entries" AS PERMISSIVE FOR SELECT TO "authenticated" USING ((can_access_pond(pond_id) OR is_platform_admin()));
DROP POLICY IF EXISTS "technician_exclusion" ON "public"."seed_agreements";
CREATE POLICY "technician_exclusion" ON "public"."seed_agreements" AS RESTRICTIVE FOR ALL TO "authenticated" USING (has_app_data_access()) WITH CHECK (has_app_data_access());
DROP POLICY IF EXISTS "business logos owner delete" ON "storage"."objects";
CREATE POLICY "business logos owner delete" ON "storage"."objects" AS PERMISSIVE FOR DELETE TO "authenticated" USING (((bucket_id = 'business-logos'::text) AND ((storage.foldername(name))[1] = (auth.uid())::text)));
DROP POLICY IF EXISTS "business logos owner insert" ON "storage"."objects";
CREATE POLICY "business logos owner insert" ON "storage"."objects" AS PERMISSIVE FOR INSERT TO "authenticated" WITH CHECK (((bucket_id = 'business-logos'::text) AND ((storage.foldername(name))[1] = (auth.uid())::text)));
DROP POLICY IF EXISTS "business logos owner update" ON "storage"."objects";
CREATE POLICY "business logos owner update" ON "storage"."objects" AS PERMISSIVE FOR UPDATE TO "authenticated" USING (((bucket_id = 'business-logos'::text) AND ((storage.foldername(name))[1] = (auth.uid())::text))) WITH CHECK (((bucket_id = 'business-logos'::text) AND ((storage.foldername(name))[1] = (auth.uid())::text)));
DROP POLICY IF EXISTS "hatchery_self_write" ON "public"."hatchery_profiles";
CREATE POLICY "hatchery_self_write" ON "public"."hatchery_profiles" AS PERMISSIVE FOR ALL TO "authenticated" USING (((user_id = auth.uid()) OR is_platform_admin())) WITH CHECK (((user_id = auth.uid()) OR is_platform_admin()));
DROP POLICY IF EXISTS "feed_day_insert" ON "public"."pond_feed_day_details";
CREATE POLICY "feed_day_insert" ON "public"."pond_feed_day_details" AS PERMISSIVE FOR INSERT TO "authenticated" WITH CHECK ((can_write_pond(pond_id) AND (entered_by = auth.uid())));
DROP POLICY IF EXISTS "feed_day_update" ON "public"."pond_feed_day_details";
CREATE POLICY "feed_day_update" ON "public"."pond_feed_day_details" AS PERMISSIVE FOR UPDATE TO "authenticated" USING (can_write_pond(pond_id)) WITH CHECK ((can_write_pond(pond_id) AND (entered_by = auth.uid())));
DROP POLICY IF EXISTS "community_photos_read" ON "public"."community_photos";
CREATE POLICY "community_photos_read" ON "public"."community_photos" AS PERMISSIVE FOR SELECT TO "authenticated" USING ((community_member() AND (EXISTS ( SELECT 1
   FROM community_questions q
  WHERE (q.id = community_photos.question_id)))));
DROP POLICY IF EXISTS "community_posting_block" ON "public"."expert_answers";
CREATE POLICY "community_posting_block" ON "public"."expert_answers" AS RESTRICTIVE FOR INSERT TO "authenticated" WITH CHECK (community_can_post());
DROP POLICY IF EXISTS "technician_exclusion" ON "public"."growth_benchmarks";
CREATE POLICY "technician_exclusion" ON "public"."growth_benchmarks" AS RESTRICTIVE FOR ALL TO "authenticated" USING (has_app_data_access()) WITH CHECK (has_app_data_access());
DROP POLICY IF EXISTS "opportunity_read" ON "public"."harvest_opportunities";
CREATE POLICY "opportunity_read" ON "public"."harvest_opportunities" AS PERMISSIVE FOR SELECT TO "authenticated" USING ((is_platform_admin() OR (EXISTS ( SELECT 1
   FROM harvest_invites i
  WHERE ((i.opportunity_id = harvest_opportunities.id) AND is_approved_buyer(i.buyer_id))))));
DROP POLICY IF EXISTS "technician_exclusion" ON "public"."hatchery_profiles";
CREATE POLICY "technician_exclusion" ON "public"."hatchery_profiles" AS RESTRICTIVE FOR ALL TO "authenticated" USING (has_app_data_access()) WITH CHECK (has_app_data_access());
DROP POLICY IF EXISTS "expenses_member_insert" ON "public"."manual_expenses";
CREATE POLICY "expenses_member_insert" ON "public"."manual_expenses" AS PERMISSIVE FOR INSERT TO "authenticated" WITH CHECK ((can_write_pond(pond_id) AND (entered_by = auth.uid())));
DROP POLICY IF EXISTS "expenses_member_select" ON "public"."manual_expenses";
CREATE POLICY "expenses_member_select" ON "public"."manual_expenses" AS PERMISSIVE FOR SELECT TO "authenticated" USING ((can_view_pond_financials(pond_id) OR is_platform_admin()));
DROP POLICY IF EXISTS "technician_exclusion" ON "public"."platform_settings";
CREATE POLICY "technician_exclusion" ON "public"."platform_settings" AS RESTRICTIVE FOR ALL TO "authenticated" USING (has_app_data_access()) WITH CHECK (has_app_data_access());
DROP POLICY IF EXISTS "store_pl_records_read" ON "public"."store_pl_records";
CREATE POLICY "store_pl_records_read" ON "public"."store_pl_records" AS PERMISSIVE FOR SELECT TO "authenticated" USING (is_farm_member(farm_id));
DROP POLICY IF EXISTS "notifications_self_update" ON "public"."notifications";
CREATE POLICY "notifications_self_update" ON "public"."notifications" AS PERMISSIVE FOR UPDATE TO "authenticated" USING ((user_id = auth.uid()));
DROP POLICY IF EXISTS "technician_exclusion" ON "public"."buyer_join_requests";
CREATE POLICY "technician_exclusion" ON "public"."buyer_join_requests" AS RESTRICTIVE FOR ALL TO "authenticated" USING (has_app_data_access()) WITH CHECK (has_app_data_access());
DROP POLICY IF EXISTS "community_answers_read" ON "public"."community_answers";
CREATE POLICY "community_answers_read" ON "public"."community_answers" AS PERMISSIVE FOR SELECT TO "authenticated" USING ((community_member() AND (is_platform_admin() OR ((removed_at IS NULL) AND (EXISTS ( SELECT 1
   FROM community_questions q
  WHERE ((q.id = community_answers.question_id) AND (q.removed_at IS NULL))))))));
DROP POLICY IF EXISTS "community_reports_read" ON "public"."community_reports";
CREATE POLICY "community_reports_read" ON "public"."community_reports" AS PERMISSIVE FOR SELECT TO "authenticated" USING ((is_platform_admin() OR (community_member() AND (reporter_id = auth.uid()))));
DROP POLICY IF EXISTS "community_posting_block" ON "public"."expert_questions";
CREATE POLICY "community_posting_block" ON "public"."expert_questions" AS RESTRICTIVE FOR INSERT TO "authenticated" WITH CHECK (community_can_post());
DROP POLICY IF EXISTS "technician_exclusion" ON "public"."harvest_submissions";
CREATE POLICY "technician_exclusion" ON "public"."harvest_submissions" AS RESTRICTIVE FOR ALL TO "authenticated" USING (has_app_data_access()) WITH CHECK (has_app_data_access());
DROP POLICY IF EXISTS "platform_settings_read" ON "public"."platform_settings";
CREATE POLICY "platform_settings_read" ON "public"."platform_settings" AS PERMISSIVE FOR SELECT TO "authenticated" USING (true);
DROP POLICY IF EXISTS "technician_exclusion" ON "public"."pond_seed_stockings";
CREATE POLICY "technician_exclusion" ON "public"."pond_seed_stockings" AS RESTRICTIVE FOR ALL TO "authenticated" USING (has_app_data_access()) WITH CHECK (has_app_data_access());
DROP POLICY IF EXISTS "allocations_farmer" ON "public"."seed_pond_allocations";
CREATE POLICY "allocations_farmer" ON "public"."seed_pond_allocations" AS PERMISSIVE FOR SELECT TO "authenticated" USING (((EXISTS ( SELECT 1
   FROM seed_agreements a
  WHERE ((a.id = seed_pond_allocations.seed_agreement_id) AND ((a.farmer_user_id = auth.uid()) OR (EXISTS ( SELECT 1
           FROM hatchery_profiles h
          WHERE ((h.id = a.hatchery_id) AND (h.user_id = auth.uid())))))))) OR is_platform_admin()));
DROP POLICY IF EXISTS "invitations_owner_select" ON "public"."farm_invitations";
CREATE POLICY "invitations_owner_select" ON "public"."farm_invitations" AS PERMISSIVE FOR SELECT TO "authenticated" USING (((EXISTS ( SELECT 1
   FROM farms f
  WHERE ((f.id = farm_invitations.farm_id) AND (f.owner_user_id = auth.uid())))) OR is_platform_admin()));
DROP POLICY IF EXISTS "app_catalog_read" ON "public"."application_catalog_items";
CREATE POLICY "app_catalog_read" ON "public"."application_catalog_items" AS PERMISSIVE FOR SELECT TO "authenticated" USING (((scope = 'PLATFORM'::catalog_scope) OR ((farm_id IS NOT NULL) AND is_farm_member(farm_id)) OR is_platform_admin()));
DROP POLICY IF EXISTS "technician_exclusion" ON "public"."growth_benchmark_days";
CREATE POLICY "technician_exclusion" ON "public"."growth_benchmark_days" AS RESTRICTIVE FOR ALL TO "authenticated" USING (has_app_data_access()) WITH CHECK (has_app_data_access());
DROP POLICY IF EXISTS "technician_exclusion" ON "public"."harvest_finalizations";
CREATE POLICY "technician_exclusion" ON "public"."harvest_finalizations" AS RESTRICTIVE FOR ALL TO "authenticated" USING (has_app_data_access()) WITH CHECK (has_app_data_access());
DROP POLICY IF EXISTS "inventory_products_read" ON "public"."inventory_products";
CREATE POLICY "inventory_products_read" ON "public"."inventory_products" AS PERMISSIVE FOR SELECT TO "authenticated" USING (is_farm_member(farm_id));
DROP POLICY IF EXISTS "inventory_receipts_read" ON "public"."inventory_receipts";
CREATE POLICY "inventory_receipts_read" ON "public"."inventory_receipts" AS PERMISSIVE FOR SELECT TO "authenticated" USING ((EXISTS ( SELECT 1
   FROM inventory_products p
  WHERE ((p.id = inventory_receipts.product_id) AND owns_inventory_farm(p.farm_id)))));
DROP POLICY IF EXISTS "inventory_removals_read" ON "public"."inventory_removals";
CREATE POLICY "inventory_removals_read" ON "public"."inventory_removals" AS PERMISSIVE FOR SELECT TO "authenticated" USING ((EXISTS ( SELECT 1
   FROM inventory_products p
  WHERE ((p.id = inventory_removals.product_id) AND owns_inventory_farm(p.farm_id)))));
DROP POLICY IF EXISTS "technician_exclusion" ON "public"."seed_pond_allocations";
CREATE POLICY "technician_exclusion" ON "public"."seed_pond_allocations" AS RESTRICTIVE FOR ALL TO "authenticated" USING (has_app_data_access()) WITH CHECK (has_app_data_access());
DROP POLICY IF EXISTS "business logos authenticated read" ON "storage"."objects";
CREATE POLICY "business logos authenticated read" ON "storage"."objects" AS PERMISSIVE FOR SELECT TO "authenticated" USING ((bucket_id = 'business-logos'::text));
DROP POLICY IF EXISTS "buyer_join_request_read" ON "public"."buyer_join_requests";
CREATE POLICY "buyer_join_request_read" ON "public"."buyer_join_requests" AS PERMISSIVE FOR SELECT TO "authenticated" USING (((applicant_user_id = auth.uid()) OR is_platform_admin()));
DROP POLICY IF EXISTS "technician_exclusion" ON "public"."hatchery_join_requests";
CREATE POLICY "technician_exclusion" ON "public"."hatchery_join_requests" AS RESTRICTIVE FOR ALL TO "authenticated" USING (has_app_data_access()) WITH CHECK (has_app_data_access());
DROP POLICY IF EXISTS "apps_member_insert" ON "public"."pond_application_entries";
CREATE POLICY "apps_member_insert" ON "public"."pond_application_entries" AS PERMISSIVE FOR INSERT TO "authenticated" WITH CHECK ((can_write_pond(pond_id) AND (entered_by = auth.uid())));
DROP POLICY IF EXISTS "apps_member_select" ON "public"."pond_application_entries";
CREATE POLICY "apps_member_select" ON "public"."pond_application_entries" AS PERMISSIVE FOR SELECT TO "authenticated" USING ((can_access_pond(pond_id) OR is_platform_admin()));
DROP POLICY IF EXISTS "apps_member_update" ON "public"."pond_application_entries";
CREATE POLICY "apps_member_update" ON "public"."pond_application_entries" AS PERMISSIVE FOR UPDATE TO "authenticated" USING (can_write_pond(pond_id)) WITH CHECK ((can_write_pond(pond_id) AND (entered_by = auth.uid())));
DROP POLICY IF EXISTS "community_questions_read" ON "public"."community_questions";
CREATE POLICY "community_questions_read" ON "public"."community_questions" AS PERMISSIVE FOR SELECT TO "authenticated" USING ((community_member() AND ((removed_at IS NULL) OR is_platform_admin())));
DROP POLICY IF EXISTS "nursery_transfer_read" ON "public"."pond_nursery_transfers";
CREATE POLICY "nursery_transfer_read" ON "public"."pond_nursery_transfers" AS PERMISSIVE FOR SELECT TO "authenticated" USING ((can_access_pond(source_pond_id) OR can_access_pond(destination_pond_id) OR is_platform_admin()));
DROP POLICY IF EXISTS "technician_exclusion" ON "public"."reference_shrimp_prices";
CREATE POLICY "technician_exclusion" ON "public"."reference_shrimp_prices" AS RESTRICTIVE FOR ALL TO "authenticated" USING (has_app_data_access()) WITH CHECK (has_app_data_access());
DROP POLICY IF EXISTS "reference_prices_read" ON "public"."reference_shrimp_prices";
CREATE POLICY "reference_prices_read" ON "public"."reference_shrimp_prices" AS PERMISSIVE FOR SELECT TO "authenticated" USING (true);
DROP POLICY IF EXISTS "technician_exclusion" ON "public"."application_catalog_items";
CREATE POLICY "technician_exclusion" ON "public"."application_catalog_items" AS RESTRICTIVE FOR ALL TO "authenticated" USING (has_app_data_access()) WITH CHECK (has_app_data_access());
DROP POLICY IF EXISTS "report_selection_read" ON "public"."farmer_report_selections";
CREATE POLICY "report_selection_read" ON "public"."farmer_report_selections" AS PERMISSIVE FOR SELECT TO "authenticated" USING (((owner_user_id = auth.uid()) AND is_farm_member(farm_id)));
DROP POLICY IF EXISTS "metrics_financial_select" ON "public"."pond_metric_snapshots";
CREATE POLICY "metrics_financial_select" ON "public"."pond_metric_snapshots" AS PERMISSIVE FOR SELECT TO "authenticated" USING ((can_view_pond_financials(pond_id) OR is_platform_admin()));
DROP POLICY IF EXISTS "reference_prices_admin" ON "public"."reference_shrimp_prices";
CREATE POLICY "reference_prices_admin" ON "public"."reference_shrimp_prices" AS PERMISSIVE FOR ALL TO "authenticated" USING (is_platform_admin()) WITH CHECK (is_platform_admin());
DROP POLICY IF EXISTS "pond_access_owner_write" ON "public"."farm_member_pond_access";
CREATE POLICY "pond_access_owner_write" ON "public"."farm_member_pond_access" AS PERMISSIVE FOR ALL TO "authenticated" USING (((EXISTS ( SELECT 1
   FROM (farm_members fm
     JOIN farms f ON ((f.id = fm.farm_id)))
  WHERE ((fm.id = farm_member_pond_access.farm_member_id) AND (f.owner_user_id = auth.uid())))) OR is_platform_admin())) WITH CHECK (((EXISTS ( SELECT 1
   FROM (farm_members fm
     JOIN farms f ON ((f.id = fm.farm_id)))
  WHERE ((fm.id = farm_member_pond_access.farm_member_id) AND (f.owner_user_id = auth.uid())))) OR is_platform_admin()));
DROP POLICY IF EXISTS "app_catalog_farm_write" ON "public"."application_catalog_items";
CREATE POLICY "app_catalog_farm_write" ON "public"."application_catalog_items" AS PERMISSIVE FOR INSERT TO "authenticated" WITH CHECK ((((scope = 'FARM'::catalog_scope) AND (farm_id IS NOT NULL) AND is_farm_member(farm_id) AND (created_by = auth.uid())) OR is_platform_admin()));
DROP POLICY IF EXISTS "harvest_final_participants" ON "public"."harvest_finalizations";
CREATE POLICY "harvest_final_participants" ON "public"."harvest_finalizations" AS PERMISSIVE FOR SELECT TO "authenticated" USING (((EXISTS ( SELECT 1
   FROM (harvests h
     JOIN buyer_deals d ON ((d.id = h.deal_id)))
  WHERE ((h.id = harvest_finalizations.harvest_id) AND ((d.farmer_user_id = auth.uid()) OR (EXISTS ( SELECT 1
           FROM buyer_profiles b
          WHERE ((b.id = d.buyer_id) AND (b.user_id = auth.uid())))))))) OR is_platform_admin()));
DROP POLICY IF EXISTS "inventory_allocations_read" ON "public"."inventory_allocations";
CREATE POLICY "inventory_allocations_read" ON "public"."inventory_allocations" AS PERMISSIVE FOR SELECT TO "authenticated" USING ((EXISTS ( SELECT 1
   FROM inventory_usage u
  WHERE ((u.id = inventory_allocations.usage_id) AND can_view_pond_financials(u.pond_id)))));
DROP POLICY IF EXISTS "reference_price_lists_read" ON "public"."reference_price_lists";
CREATE POLICY "reference_price_lists_read" ON "public"."reference_price_lists" AS PERMISSIVE FOR SELECT TO "authenticated" USING (has_app_data_access());
DROP POLICY IF EXISTS "pond_access_member_select" ON "public"."farm_member_pond_access";
CREATE POLICY "pond_access_member_select" ON "public"."farm_member_pond_access" AS PERMISSIVE FOR SELECT TO "authenticated" USING (((EXISTS ( SELECT 1
   FROM farm_members fm
  WHERE ((fm.id = farm_member_pond_access.farm_member_id) AND is_farm_member(fm.farm_id)))) OR is_platform_admin()));
DROP POLICY IF EXISTS "hatchery_join_request_read" ON "public"."hatchery_join_requests";
CREATE POLICY "hatchery_join_request_read" ON "public"."hatchery_join_requests" AS PERMISSIVE FOR SELECT TO "authenticated" USING (((applicant_user_id = auth.uid()) OR is_platform_admin()));
DROP POLICY IF EXISTS "community_restrictions_read" ON "public"."community_restrictions";
CREATE POLICY "community_restrictions_read" ON "public"."community_restrictions" AS PERMISSIVE FOR SELECT TO "authenticated" USING ((is_platform_admin() OR ((user_id = auth.uid()) AND community_member())));
DROP POLICY IF EXISTS "technician_exclusion" ON "public"."hatchery_species_availability";
CREATE POLICY "technician_exclusion" ON "public"."hatchery_species_availability" AS RESTRICTIVE FOR ALL TO "authenticated" USING (has_app_data_access()) WITH CHECK (has_app_data_access());
DROP POLICY IF EXISTS "inventory_stock_totals_read" ON "public"."inventory_stock_totals";
CREATE POLICY "inventory_stock_totals_read" ON "public"."inventory_stock_totals" AS PERMISSIVE FOR SELECT TO "authenticated" USING ((EXISTS ( SELECT 1
   FROM inventory_products p
  WHERE ((p.id = inventory_stock_totals.product_id) AND is_farm_member(p.farm_id)))));
DROP POLICY IF EXISTS "harvest_submissions_participants" ON "public"."harvest_submissions";
CREATE POLICY "harvest_submissions_participants" ON "public"."harvest_submissions" AS PERMISSIVE FOR SELECT TO "authenticated" USING (((EXISTS ( SELECT 1
   FROM (harvests h
     JOIN buyer_deals d ON ((d.id = h.deal_id)))
  WHERE ((h.id = harvest_submissions.harvest_id) AND ((d.farmer_user_id = auth.uid()) OR (EXISTS ( SELECT 1
           FROM buyer_profiles b
          WHERE ((b.id = d.buyer_id) AND (b.user_id = auth.uid())))))))) OR is_platform_admin()));
DROP POLICY IF EXISTS "hatch_availability_read" ON "public"."hatchery_species_availability";
CREATE POLICY "hatch_availability_read" ON "public"."hatchery_species_availability" AS PERMISSIVE FOR SELECT TO "authenticated" USING (((EXISTS ( SELECT 1
   FROM hatchery_profiles h
  WHERE ((h.id = hatchery_species_availability.hatchery_id) AND (((h.verification_status = 'VERIFIED'::verification_status) AND can_view_marketplace()) OR (h.user_id = auth.uid()))))) OR is_platform_admin()));
DROP POLICY IF EXISTS "growth_benchmarks_authenticated_read" ON "public"."growth_benchmarks";
CREATE POLICY "growth_benchmarks_authenticated_read" ON "public"."growth_benchmarks" AS PERMISSIVE FOR SELECT TO "authenticated" USING (true);
DROP POLICY IF EXISTS "hatch_availability_write" ON "public"."hatchery_species_availability";
CREATE POLICY "hatch_availability_write" ON "public"."hatchery_species_availability" AS PERMISSIVE FOR ALL TO "authenticated" USING (((EXISTS ( SELECT 1
   FROM hatchery_profiles h
  WHERE ((h.id = hatchery_species_availability.hatchery_id) AND (h.user_id = auth.uid())))) OR is_platform_admin())) WITH CHECK (((EXISTS ( SELECT 1
   FROM hatchery_profiles h
  WHERE ((h.id = hatchery_species_availability.hatchery_id) AND (h.user_id = auth.uid())))) OR is_platform_admin()));
DROP POLICY IF EXISTS "nursery_allocation_read" ON "public"."pond_nursery_transfer_allocations";
CREATE POLICY "nursery_allocation_read" ON "public"."pond_nursery_transfer_allocations" AS PERMISSIVE FOR SELECT TO "authenticated" USING ((can_view_pond_financials(source_pond_id) OR can_view_pond_financials(destination_pond_id) OR is_platform_admin()));
DROP POLICY IF EXISTS "pond_growth_observations_member_read" ON "public"."pond_growth_observations";
CREATE POLICY "pond_growth_observations_member_read" ON "public"."pond_growth_observations" AS PERMISSIVE FOR SELECT TO "authenticated" USING ((can_access_pond(pond_id) OR is_platform_admin()));
DROP POLICY IF EXISTS "growth_benchmark_days_authenticated_read" ON "public"."growth_benchmark_days";
CREATE POLICY "growth_benchmark_days_authenticated_read" ON "public"."growth_benchmark_days" AS PERMISSIVE FOR SELECT TO "authenticated" USING (true);
DROP POLICY IF EXISTS "inventory_removal_allocations_read" ON "public"."inventory_removal_allocations";
CREATE POLICY "inventory_removal_allocations_read" ON "public"."inventory_removal_allocations" AS PERMISSIVE FOR SELECT TO "authenticated" USING ((EXISTS ( SELECT 1
   FROM inventory_removals r
  WHERE (r.id = inventory_removal_allocations.removal_id))));
-- Verify the complete known table/function/trigger catalog before commit.

DO $verify$
DECLARE expected jsonb := '{"tables":{"farms":["93b9e95135bf4538e59a21dc93091a1a"],"ponds":["28eac9c5e17194468c0014f5de444055"],"reviews":["643e6810e12f96a7c0d9c24368c71f3b"],"harvests":["a26c5c36c0bf1e2981b2c86f1e703382"],"profiles":["dfc494cbe066613107c7a80f02322af7"],"audit_logs":["b279194e7eff71d87783d7102b5f5d85"],"feed_rules":["cc7d676f2c002867e2e5a2a3b89edf84"],"pond_stars":["40f5cb108ef37dcdc2e1ab09b1555be0"],"buyer_deals":["1ab94796a2720c5daa57b18b06a886d7"],"feed_prices":["569b385a1b28969a9a7bda493f60a598"],"pond_blocks":["1cfb5c39fa3bf989c552b7c942bb7c8f"],"buyer_prices":["61fd2b145a93be0d5abc365e0d664dfe"],"farm_members":["c82f64ac74fdc526733d0a72ce504381"],"count_samples":["b2efe3bf59a3c74907d49a012b6c8a32"],"feed_products":["59184a036d8e784b21cab2dbccbe3dfb"],"notifications":["4b8afe73b9b75152b60f12b9268e0d44"],"safety_events":["0b576538eb0efff554bb5518ef081a34"],"buyer_profiles":["f00b23adbd8e2f6d02f1a07424631eff"],"expert_answers":["38d2dab017258424ad2f0d1070c7c3fd"],"harvest_awards":["a5290a71c3ac24e77fc7cea5b0c9ab28"],"community_likes":["19ae7fdbb6486634cabbb09858b989f9"],"harvest_invites":["f3d48afc2aecd63ea1f39d9d84257794"],"inventory_usage":["acf69022743936faf0f30c77270f9d13"],"manual_expenses":["e212443e6b391cc951689020db9963d5"],"seed_agreements":["55ec483f3d83de83a98de7b811f4bafe"],"community_photos":["cd3b549149897b3552d5d0acfb910fed"],"expert_questions":["4098b6a9b2b008f96fdaf1aed43872c0"],"farm_invitations":["7d47db789a5e059d23ebddce90d186c2"],"harvest_messages":["cdef324f61faa577f9ed94b1757100d1"],"pond_crop_cycles":["c2f95019b1085eadb518c057834e87ac"],"pond_tray_checks":["02d2c861712fcf703a3efbeb6eac1295"],"store_pl_records":["84832be9f065c30b5d62003dde176c6c"],"community_answers":["2d4be7321d2e6d166e7bea0fdd97acac"],"community_reports":["ddade57d6f39117ea0381b71e47f4706"],"growth_benchmarks":["47888ee52dab719078b6a78c19d15778"],"hatchery_profiles":["434cbbe38bf7a41f12b2ac0bf10df121"],"platform_settings":["2ce617ca0345fc960c1a08f4b398a247"],"pond_cycle_shares":["4b50b5f12e4a28b4d17d51703ac04a44"],"pond_feed_entries":["75a3ba98c265b10afaac1c1ddb4a7052"],"pond_preparations":["88fa2a736e31d34fce5abe216ea24499"],"shared_pond_stars":["8270472cc93745e7afc449f67836f7a0"],"inventory_products":["c7cd53bc78a72ef36c7a3515a1a8b5b5"],"inventory_receipts":["6c36aa88d91876a3a6406916999dd2bd"],"inventory_removals":["bad01738bca77ec7ff0f852bbdbd8282"],"pond_block_members":["ad9457b9ccc0da5b6d1acf418d80cb02"],"pond_water_reports":["d722fe65cc9b7e69457a19a618c64bdf","bf3e073ebde394a10574db6c2d17b5f6"],"buyer_join_requests":["cb3ce4d65490ccdd0becffe9aaf0a05b"],"community_questions":["6df9fb6fa7d89add05335534bb451be0"],"farm_record_origins":["3c636c5cbcd6c22bde6a2faa70886e25"],"farm_reset_requests":["d8540e098a428601980ebb4276314ed7"],"harvest_submissions":["0164bfcd4083702f9a14bee31f4a8001"],"pond_cycle_counters":["c40d6c83564bae7e723a185dafa22e14"],"pond_seed_stockings":["e24eacb2da00a93cbb6d70605f777654"],"pond_vibrio_reports":["28d441e7335c3b389f3a9fdf1446a4e3"],"pond_activity_events":["2fbb24b249b8dc4b9c0dbeb8fd77be72"],"pond_harvest_records":["c2d0130d97a105fd79e44d6e29889732"],"growth_benchmark_days":["33b52f179de95fdad02516b963a2832b"],"harvest_finalizations":["033e37ae465f4cce2118c1570d89792a"],"harvest_opportunities":["a67613e452ec312d65030726ff44d319"],"inventory_allocations":["5a565011de6d27825087166d2ab027ce"],"pond_feed_day_details":["fb0baf3370847acce3dcd9abf1779832"],"pond_metric_snapshots":["aed16fa04eca121c4d21f53b272f3e92"],"reference_price_lists":["6f46428506ba9f90ba6daecb87e5a634"],"seed_pond_allocations":["5e5e542a4f6a679789168345c7e5524a"],"store_activity_events":["22657f30539a05f5bb3c175a2b49821f"],"community_restrictions":["b7350b75a86fe086bf23289417d77bb7"],"hatchery_join_requests":["2ca84f8f2c8b631e64224d1006355e50"],"inventory_stock_totals":["02cbc57c623f6bd9ad530aa66cd82aff"],"pond_nursery_transfers":["e26cfdf85fece44b7f407a8a2b006e73"],"farm_feed_catalog_links":["297eba55e3a716e30d951b473b6ae23f"],"farm_member_pond_access":["ab38525779f48237003c171b722217e0"],"pond_cycle_record_links":["b0f8d1aeba512622a8ca09f52d8fb4c6"],"reference_shrimp_prices":["e77a8ab6f62519f4dd8d32a1930a4bb9"],"store_pl_cost_movements":["4856ed3bc62265dfe3d0306063ecf89a"],"farmer_report_selections":["29ce19fb2a611420d7fc52949f79cada"],"pond_application_entries":["6e8fa91a3e65ed422d329c70460be3c5"],"pond_cycle_edit_requests":["740bac08233c53c9f667b0e311c9fee6"],"pond_growth_observations":["7995d8d89fa9c8a880fb5926b231314d"],"pond_share_lookup_limits":["4b84406d03d20a73fbb8cebab87deba2"],"store_lifecycle_requests":["5d626d7933fdef230f44f59112b612b5"],"store_purchase_deletions":["e0e67506016f3a5f67106428fc0c748b"],"application_catalog_items":["0fb31bcf10519f3e24729c66c8bebb8f"],"farm_reset_deletion_scope":["ee7991b2176ba6ad92fc9240ff7de655"],"store_entry_edit_requests":["4e423c2fbb110cd823248cdbc20fa5bb"],"store_pl_removal_requests":["ad3c0ecca5e0bb80afc235650d03d19d"],"hatchery_species_availability":["8fd2287ac31a3959211a21543f4f8bd3"],"inventory_removal_allocations":["cf3a9b5234b68b119cebfe7ba248e7c6"],"pond_share_successful_lookups":["988e435c46f03d4f77d006cdd275c3b0"],"pond_nursery_transfer_allocations":["44de6c508bbd94d680da810b7a704f8a"]},"functions":{"set_updated_at()":["f31948008b047f54d336ef723d348815"],"is_expert_staff()":["3a1477d605ef693cd6a39b2872f407cf"],"community_member()":["fceb8c1a0679adcab2eb3ac8cca87490"],"keep_record_pond()":["75f3ef643636611fe080d6b3bbcb5dff"],"is_platform_admin()":["535b5310cf96dbc70878afaf7e57bd45"],"community_can_post()":["40429d2d89f7b524490103b54076c5b9"],"valid_mobile(p text)":["ff89d4da3b04ff7b693e79c378e5e432"],"audit_pond_boundary()":["ecea5a7c73fe650027c3e83112f97eea"],"current_report_farm()":["2feba8b4f21898fcb4666ad3f7d26bea"],"has_app_data_access()":["967e064c314dbd72a4c80b717c9e939a"],"can_view_marketplace()":["ab5d45cb467d9bf9605663794bcd47f5"],"handle_new_auth_user()":["e450399785a9d7397b7cbfc7e2d25329"],"bind_feed_record_crop()":["991c7bc38a46dde0618285292d8b7860"],"capture_pond_activity()":["471567424d03be05b23f6c097f0efca1"],"capture_store_pl_cost()":["cc2c0f2c20e995c4f731b8cca1791366"],"get_pond_organization()":["7fe993b0e9e80bf9bd85dfc65c01b028"],"guard_store_lifecycle()":["de99970fc0f29471eeb9849cb67a5806"],"inherit_nursery_batch()":["09b0db642e9896b326f76418bfa0557b"],"validate_buyer_mobile()":["ef101e510a1e1da053787a1ed74213d2"],"validate_quick_record()":["1683a4d1699079cba7825a2781ba8af1"],"capture_store_activity()":["03ebb50d4bfebe560baa12f31615a65c"],"guard_daily_lab_report()":["7f37f390428c985e1cef9ab37abfbbe1"],"pond_share_active_user()":["08722414cd155f5ee736061ace256cef"],"set_cycle_registration()":["e9f9453f651d330dc1e76d4b8bcc9620"],"validate_farm_timezone()":["75034226651a44eb69ba744aad085947"],"validate_pond_boundary()":["5df3b2000f24bd80b1aae6a0bd68672c"],"validate_vibrio_report()":["72b2a46631b7d7d16c0caf0816aef253"],"audit_pond_location_pin()":["61e4c41fb077ec9ec441c41344e5ca2d"],"prevent_second_stocking()":["78973ea4855f159f7658ad5c182d92c8"],"protect_reset_workspace()":["ef0cfb81fcd1140f2e93694744ebea08"],"snapshot_store_addition()":["331e1575eb3a74fe5064eab220e82615"],"touch_pond_location_pin()":["6eaed5934b64418d3943976dde91b4a3"],"touch_sampling_revision()":["8d093b794991553cc80899eb142816a9"],"assign_pond_cycle_number()":["056abc2e0edf9042fcffa95086646cd6"],"community_assert_posting()":["da2f520a47a6f671f3babb97d2b8de81"],"get_farm_team(p_farm uuid)":["da37c8bf4f33d96d578d1e64980460e9"],"get_farmer_report_cycles()":["d60df4173850bb3664b08e47201d9f61"],"guard_inventory_activity()":["18c088e6871b47ecf6312945b6e36e70"],"protect_store_pl_expense()":["69bcb14bab615cc3052017b80a94515c"],"remember_pl_purchase_use()":["e790a6aaf9e92fb546342ec48f40b7cf"],"can_write_pond(p_pond uuid)":["acf605f64908ffe2e43bb05033ff1b50"],"guard_harvest_observation()":["85cb85ebae111c7c9f89e414d91b2c6b"],"guard_store_pond_activity()":["def9564577831b876e4b480610ee35d6"],"inherit_nursery_crop_name()":["49e754fdfca86779b2b9e495a8578603"],"is_farm_member(p_farm uuid)":["20b7137a7139f28635bfd83c2d2156e6"],"validate_feed_day_details()":["47a59db82fa3d0e13efab234209b02e5"],"validate_treatment_record()":["874610941c839a41efc5f7b34ae52d12"],"can_access_pond(p_pond uuid)":["486d3c98a176a3546bd0b5707e96bd9d"],"capture_initial_pond_stock()":["670116515d6432ac66084a5f798400c6"],"get_pond_cycles(p_pond uuid)":["906b6dceedf27401d76824d40ba037c6"],"is_approved_buyer(p_id uuid)":["ce04cd1699ce29b94971b89a9a2f490f"],"protect_inline_feed_ledger()":["3208892caca408f97bf7b087ebc116a8"],"require_store_feed_product()":["632c9d20f6f6277cbe89b8d2f0175f2a"],"track_reference_price_list()":["d4dde35eb62693d8ece898799d8e0dc2"],"validate_count_sample_date()":["77673f36a4eb25b21738c6ccaf243d3e"],"clear_deleted_farm_metadata()":["98675a342b3d718f578e0c16878a85c7"],"get_store_access(p_farm uuid)":["fc991e2f185768baa28116acb97d019f"],"guard_reset_workspace_write()":["668fc5839624747759141222bf4f2be2"],"remember_farm_record_origin()":["2c0873702fa101fe8d16a5e2120c53ae"],"audit_pond_boundary_location()":["5b5a99e6c8cf708ba2e2a0eef518306a"],"community_lock_replied_posts()":["3137c6cae225be3865e30e2805c63867"],"current_pond_crop(p_pond uuid)":["a9b8f3ff46cc40011a7e2b36f7028cee"],"validate_daily_other_expense()":["fbf44261e95ab8c6e3a9c6f857809a7a"],"attach_store_pl_stocking_cost()":["e7cbe9a4f185d6663c7e806c6be6afbd"],"bind_pond_preparation_to_crop()":["e58639238016c36324b551cf45c603dc"],"capture_store_product_details()":["18a1501d94c863cc2fd5cdf7410a84ab"],"farm_reset_record_farm(r jsonb)":["b794fa189d9582c42dcfa0c39be270db"],"invalidate_sampling_estimates()":["025e5d62da78563171881a788be062a2"],"preview_farm_reset(p_farm uuid)":["dadbdb2d864e1fa3ec6c6c3e30d7a075"],"track_store_product_selection()":["32648af5731a0269b9e383aaa790c83d"],"validate_farm_pond_assignment()":["33b0b41aec780258b265cc289f1d60ee"],"can_add_store_stock(p_farm uuid)":["99ffbdbf1ba578c50173b76a9a51e268"],"capture_pond_cycle_record_link()":["de8e1bfa3902e2131696e8713b17d618"],"capture_store_activity_details()":["fe208ea2a71366a971fd44161f13aaaf"],"capture_store_product_activity()":["79cff637b2942a76f0d4c04579b4259a"],"close_pond_cycle(p_pond_id uuid)":["a4c1f1f396adcafd95d7988d57b3e3c8"],"enforce_nursery_effective_date()":["5487c1afd22ad38bd52c5e78a8eea266"],"farm_reset_deleting(p_row jsonb)":["b7bc1238c102b019e38d7583b123f495"],"get_inventory_stock(p_farm uuid)":["51ca75f4786f532f36fe398170f106ae"],"get_pond_financials(p_pond uuid)":["118439b7fc563a6a6ff0650b83794937"],"get_pond_preparation_summaries()":["e1a5a22998d33244183935a8cfa73795"],"guard_store_product_definition()":["84783baa0f9259d89ef10caabee66852"],"normalize_store_variant_insert()":["0dec4204fe30ff59c7faaa34fe580883"],"owns_inventory_farm(p_farm uuid)":["1d2651ebe2a5336a12b9463cae8f8fc9"],"prevent_store_pl_record_change()":["714450b50ae08a97d194f7eb12322eef"],"require_stocked_pond_operation()":["a27f3beb2e36fae5e7ebd64556acc34d"],"get_store_pl_balance(p_farm uuid)":["ad6bc745f9e89fd095969cd8576b22cf"],"guard_store_purchase_usage_date()":["e94d177cd716a98a0d8db8c3a65c9031"],"prevent_duplicate_pond_identity()":["3c639f01590849f9378f7728386606b1"],"remember_inventory_purchase_use()":["5d01ed8314857671e065497a8681b27d"],"require_store_treatment_product()":["126bf0818c2eb08124bd5535673176a7"],"start_quick_cycle(p_pond_id uuid)":["d6cf2faae52028a43f87d14932e54fef"],"validate_pond_boundary_location()":["8564fb763de3694fbfb2b101c678474f"],"bind_initial_pond_cycle_expenses()":["05c161954d7d26d5e42f9d7f29df0b1b"],"farm_reset_pond_setup(p_farm uuid)":["66c26b68b7e32473d797ae976bd63ef7"],"get_pond_edit_context(p_pond uuid)":["c1a406127ea0e4729e0c86a9c77bf279"],"get_running_farm_overview_inputs()":["29e2226c19b5b9b66af5e504bdc397b1"],"get_shared_pond_cycle(p_code text)":["96f1bd9452004b485e3c8c57c61c1a77"],"get_store_batch_usage(p_farm uuid)":["b1d5bf5f00efac5623db2f315a018b02"],"get_store_crop_report(p_crop uuid)":["6a3679c2d2325f0fbe839f3271d8dfa9"],"reconcile_nursery_expense_change()":["e9da93ee4d249ba888423a0878af4ff3"],"reset_store_total_after_purchase()":["b8745a3306080785b22dc1ea995f4c89"],"revoke_closed_pond_cycle_sharing()":["5fd88fc542c1cf6026fa7027e810a47c"],"set_pond_application_recorded_at()":["fd61beb90abf11544ff5d339cb35d8db"],"validate_water_report_parameters()":["2105584a4719917a825c305095754a44"],"get_farm_report_cycles(p_farm uuid)":["16890c9014f288dffb3067d62f442223"],"get_pond_cycle_sharing(p_pond uuid)":["f594c528934b8224957130a9a9db5f2a"],"protect_pond_cycle_history_record()":["521504980bc76eed1d671c2f3869dd3d"],"refresh_biomass_after_feed_change()":["3ed85b4971e314d949cc1bbb7fbf1044"],"store_product_name_key(p_name text)":["2dc74fd20dd065b2a1df60a437e22091"],"store_product_selectable(p_id uuid)":["7b1ecd58f5155b1939ae9ac80735825f"],"validate_feeding_tray_observation()":["4ff70d91a3b8ac2eea88f932cf8c105f"],"withdraw_buyer_deal(p_deal_id uuid)":["05613122265020fe00ded4082fb30871"],"capture_store_activity_edit_values()":["5a5c6cfe23b96d0ecb9eadd2edfe6274"],"community_photo_visible(p_path text)":["92e0a15a0bbce3e20d4934af26b780e6"],"get_other_expense_input(p_pond uuid)":["633a20e3b9fb08028e527c04b0a36e8c"],"get_starred_shared_pond(p_code text)":["cf26682ad80205a2c1ac8df0ed2649eb"],"prevent_duplicate_active_pond_name()":["e77663423d30a91c819540401af19bb4"],"refresh_biomass_after_count_change()":["3ed85b4971e314d949cc1bbb7fbf1044"],"reprice_store_pl_ledger(p_farm uuid)":["c1ab42f5efed19fa2966c6edcf1e96a5"],"can_view_pond_financials(p_pond uuid)":["3a103a3de4aaf5cd3e115287127fc89c"],"cancel_harvest_opportunity(p_id uuid)":["c0e95e8112b2d70f926723b6dee8be04"],"get_farm_overview_inputs(p_farm uuid)":["0a3c7df7f2eae78a94bf664b4959f029"],"get_inventory_crop_usage(p_crop uuid)":["976342857bf1db598fc019115f583d12"],"get_inventory_pond_usage(p_farm uuid)":["966ded19366b8d1e81a02046f48cde18"],"pond_preparation_summary(p_pond uuid)":["aad8b403d2d269c08712898bb5bdf038"],"prevent_deleted_pond_record_restore()":["05a853cfa8f2cab3a2d90e667038dfa9"],"recalculate_pond_metrics(p_pond uuid)":["79c9dce50c86f051333c4e577394332a"],"reconcile_nursery_feed_entry_change()":["e2c65d2ff81a5ddb2d5be799ed36175b"],"search_shared_pond_cycle(p_code text)":["1c896c65ddf7bc8050d3553ac27190be"],"set_pond_preparation_record_context()":["09c5bab02d347d866ad05d2564e4c4e6"],"store_cycle_is_protected(p_crop uuid)":["09524f81a514d864ecd49c0700736b31"],"forget_unused_store_product(p_id uuid)":["9ef05dd8841ec5aaca5a9d96b01e56e5"],"get_live_pond_stock_value(p_pond uuid)":["c6944ff77812d1a8d96f2b40b5fed435"],"get_pond_cycle_financials(p_pond uuid)":["702b875c2f3c1d45ae72dc76ef860907"],"prevent_deleted_store_purchase_reuse()":["e7c49759fbedcec1c588f45748385277"],"reconcile_nursery_store_entry_change()":["5a9e6d5b8ac8178660103640a93e5f78"],"restore_inventory_product_with_stock()":["4add1fb145e3331c6b74fb9084a5b8c5"],"shared_pond_cycle_summary(p_code text)":["0e37a57467be2ed0a71ca6dd74ee703e"],"can_read_farm_feed_product(p_feed uuid)":["9f8a946402584335d0b2cb6ed81f95ae"],"community_photo_unattached(p_path text)":["96abe3cb12219f4e4daf8d8b8aa9fe9a"],"consume_pond_share_lookup(p_scope text)":["23ff46ec52d2b7f0243d561b6c86a39e"],"get_farm_pond_organization(p_farm uuid)":["3c29da9056f4ed6d392acb73f5d59a5a"],"move_preparation_for_nursery_stocking()":["bb37e497f5dbed0638620cffe69976a2"],"set_initial_user_type(p_type user_type)":["0bc7dd56df33527c24ddbcb06c96ca3a"],"canonical_store_feed_brand(p_brand text)":["dadd2cec5af651b37f3e8de2c4260c68"],"confirm_harvest_offer(p_message_id uuid)":["d2208af9116143f9c9c962b2ab199640"],"get_pond_insight_financials(p_pond uuid)":["b5c1ce44b861ee50e4ceddcd6d6214cf"],"calculate_pond_boundary(p_boundary jsonb)":["fd94a700731c4c3ab598eb22e56345c7"],"claim_farm_invitation(p_invite_code text)":["42f17dadaf06c9f2e1ca69fc767f8f9f"],"community_review_report(p_report_id uuid)":["26c327b912a0bf812f905d70cdd6444d"],"get_pond_crop_feed_breakdown(p_pond uuid)":["070aaa0836ab8e06b008e997ac84949b"],"get_pond_operational_metrics(p_pond uuid)":["615022690e8a1e7c17ef1b4e8d2d84fd"],"get_pond_preparation_history(p_pond uuid)":["341d50205041d266ab118b8afaa2422a"],"normalize_store_product_name(p_name text)":["a5b855ed0cb9d39bc0452436db3d7cf8"],"pond_stock_valuation_details(p_pond uuid)":["58bef0be00d42e838769868775aee72f"],"refresh_feed_derived_biomass(p_pond uuid)":["efffd4d65674d01af8568c544abe905c"],"reprice_inventory_receipt(p_receipt uuid)":["77d8763d369a0318f0721496960f1f2b"],"pond_cycle_history_feed_total(p_crop uuid)":["b263db4a13d1ac787c8fe379b3725b80"],"prevent_deleted_tray_observation_restore()":["d30a23e92111869b509c96c1842bc7a0"],"reconcile_nursery_store_costs(p_crop uuid)":["518271482671008fcde0de499dcd25ea"],"store_activity_value(source text, r jsonb)":["e2f79fda78c1a62d567774bbbaa05b44"],"store_receipt_is_protected(p_receipt uuid)":["0a33767c807a645a9b5f0640fb012aa2"],"confirm_seed_agreement(p_agreement_id uuid)":["a19a566f12207d7a7d13307bbc92926c"],"pond_activity_value(p_source text, r jsonb)":["47eb91d68cfaee4532dcb5eb18956e6b"],"store_receipt_purchase_date(p_receipt uuid)":["cead05b756fab852563127857ce1f44f"],"pond_insights_feed_percent(p_weight numeric)":["02099557d7524abe709eef953fd6dc8d"],"pond_insights_selected_snapshot(p_pond uuid)":["35dda040d3d477cdc1e15384a2042ed1"],"get_store_pl_available_purchases(p_farm uuid)":["c0fead6eb2f9cf80fa1655c2c0be7e4e"],"pond_insights_stock(p_pond uuid, p_asof date)":["b7b22b3bacf4f260caba036fced83dd7"],"accept_harvest_finalization(p_harvest_id uuid)":["2d1644293866ed2a4c7a5cd2ddbd9bc9"],"store_pl_purchase_is_protected(p_receipt uuid)":["a88978d7ff5a1b3b750df1f89b094d47"],"farm_reset_json_references(r jsonb, ids uuid[])":["c417a6347457c7a45f9abeb1ab142312"],"pond_share_fields(p_row jsonb, p_fields text[])":["d80cb2285cf9e28c6f3f16da0164dc22"],"crop_feed_breakdown(p_crop uuid, p_through date)":["40d2c0eef440d8ff165464dc2246420c"],"get_pond_cycle_history(p_pond uuid, p_crop uuid)":["33b84f9ab0c245f8e593c794b6665d05"],"nursery_crop_totals(p_crop uuid, p_through date)":["a4b59a26b5c684437dc7a83d4f90cedf"],"pond_cycle_inherited_unpriced_costs(p_crop uuid)":["ea835c458cbb356cbbd2ad4506d698ab"],"redate_inventory_usage(p_usage uuid, p_day date)":["5d787ba7858ff2629ca9657a476aebc2"],"create_pond_block(p_name text, p_pond_ids uuid[])":["a27ee3897b69a42d112958d89aa414cd"],"ensure_pond_preparation(p_pond uuid, p_crop uuid)":["a62a8bab1e1abe302d33dd18a1a3a795"],"capture_store_activity_row(p_source text, r jsonb)":["a92a06229fcdc53b3a02d55d4391d0d2"],"reconcile_nursery_crop(p_crop uuid, p_seen uuid[])":["a4e3382e62607a9569e80ea8a08d7ceb"],"start_harvest(p_deal_id uuid, p_harvest_date date)":["7ed61b3dd2736fa008c6f84f525853d1"],"remove_farm_team_member(p_farm uuid, p_member uuid)":["1fd4620b530d85f8e69a106897554485"],"save_harvest_observation(p_pond uuid, p_entry jsonb)":["3079b39a15feef7334bacc2ad526c842"],"store_activity_is_protected(p_crop uuid, p_day date)":["8bc89eaf2d7d96e8d308f9116f467f9a"],"pond_insights_total_feed(p_pond uuid, p_through date)":["7e33283ef91c760f2ddb7b30aac68ff9"],"pond_preparation_first_date(p_pond uuid, p_crop uuid)":["ae8c53db2b7b4a107c4cd21f6a46564f"],"save_store_activity_details(k text, b jsonb, a jsonb)":["22e3ad350cfed6df684039bb2e41d0c1"],"delete_farmer_report_selection(p_farm uuid, p_id uuid)":["177bd4a6290e2357df471a987f627878"],"pond_insights_weight(p_density numeric, p_doc integer)":["3685f47814d3db8419e36702bfbbba54"],"set_pond_cycle_sharing(p_pond uuid, p_visibility text)":["38b5bb5394e4b57b84e283d92e371d44"],"community_set_like(p_question_id uuid, p_liked boolean)":["31ce10fd01104a92a7fca45271e0b3aa"],"respond_to_buyer_deal(p_deal_id uuid, p_accept boolean)":["c161e7dd56483767482549b0e648c734"],"resize_inventory_usage(p_usage uuid, p_quantity numeric)":["d8c7c85349a36320fdea5b3e0296d9e5"],"set_technician_access(p_user_id uuid, p_enabled boolean)":["2239ca3c6f1f272851891e8ae3c1cb6f"],"moderate_review(p_review_id uuid, p_status review_status)":["81e0c170247fe23145f2ae2514486b4e"],"save_feeding_tray_observation(p_pond uuid, p_entry jsonb)":["7a3fc1125bf13b3838ba9a786bd3501e"],"pond_cycle_feed_display_name(p_feed uuid, p_inventory uuid)":["95336bb383b4e318843a655b882b1e14"],"get_store_purchase_dependencies(p_farm uuid, p_receipt uuid)":["7840abfc59f549dfe70e06a608e0c6a6"],"save_feeding_tray_observations(p_pond uuid, p_entries jsonb)":["f011a91537155496dfe9338d3f3a3214"],"store_category_only_change(before_row jsonb, after_row jsonb)":["9653618c8cd549bbc52dce6294b01f4a"],"nursery_allocation_quote(p_crop uuid, p_day date, p_pl bigint)":["8e840458195ce88f63c4296bae3ff2dc"],"pond_cycle_application_category(p_inventory uuid, p_pond uuid)":["bdab51a2927705d5bfe0fb0f25a12793"],"reconcile_store_costs_after_reprice(p_crop uuid, p_seen uuid[])":["f1707f8c08d10c9ebedd83b0d42b1921"],"update_pond_block(p_block uuid, p_name text, p_pond_ids uuid[])":["2a29160960aa2547f8722513f49b9e02"],"reset_farm_data(p_request uuid, p_farm uuid, p_confirmation text)":["73a6435e85a0c1f15e95347076c5b5de"],"set_platform_application_active(p_item_id uuid, p_active boolean)":["ad7958d084f9999370a7adffbfa11ad2"],"create_farm_pond_block(p_farm uuid, p_name text, p_pond_ids uuid[])":["343ea988d78e09fb5620846097b0bca1"],"create_farm_workspace(p_name text, p_location text, p_request uuid)":["d5e20ca67d81426c89841394ce3bbb33"],"reconcile_nursery_feed_after_edit(p_pond_id uuid, p_feed_date date)":["414c0b6e73b62673444d5a38969b4277"],"send_harvest_message(p_invite_id uuid, p_body text, p_price numeric)":["a212528936d23569ec6ea3a1d78b101d"],"set_pond_starred(p_pond uuid, p_shared_code text, p_starred boolean)":["afbb204d0d4a76628314f7dbad82f5c6"],"resolve_store_edit_product(p_farm uuid, p_product jsonb, p_unit text)":["a657c18d5f314a56c6aca7647f78034f"],"community_block_user(p_user_id uuid, p_blocked boolean, p_reason text)":["2def2d57853936c23ef073a2ef3d884d"],"get_store_edit_history(p_farm uuid, p_offset integer, p_limit integer)":["6293ac07a80efa47302b8279c5d0a73c"],"save_pond_record_entries(p_pond uuid, p_feed boolean, p_entries jsonb)":["6ec93c870de78fbf7eca09c916223004"],"delete_feed(p_pond_id uuid, p_feed_date date, p_session_number integer)":["7a675ce6a40693b99e3b5ad34ed9b5cc"],"get_store_stock_history(p_farm uuid, p_offset integer, p_limit integer)":["a6035a4daebb63f7e75d480f6104342b"],"get_farm_reset_cleanup(p_request uuid, p_farm uuid, p_confirmation text)":["e4a5a3e6bc354c9ea92fbd9e73e0e640"],"update_daily_report_observation(p_kind text, p_pond uuid, p_entry jsonb)":["894e3e4b0b2f9bffed85795d504537c2"],"reset_farm_data_cleanly(p_request uuid, p_farm uuid, p_confirmation text)":["61a59161ed085bacc6a650f691978977"],"set_store_variant_retired(p_farm uuid, p_product uuid, p_retired boolean)":["73a7681967a37e29767f4b3e26059005"],"community_remove_post(p_question_id uuid, p_answer_id uuid, p_reason text)":["264a168f110271119f4a3b746de6d253"],"get_store_monthly_consumption(p_farm_id uuid, p_month date, p_pond_id uuid)":["b58126323cf554aff7891e746c2f8c84"],"respond_seed_purchase(p_agreement_id uuid, p_accept boolean, p_reason text)":["3dfba34aa902f56fad927f667ae3d103"],"capture_store_activity_details_row(source text, r jsonb, historical boolean)":["7590a98460614b28f991c5251c067f19"],"reset_farm_data_completely(p_request uuid, p_farm uuid, p_confirmation text)":["6a2a88300cd8456e49c438bef55c1f80"],"resolve_store_category_product(p_farm uuid, p_product uuid, p_category text)":["4896c4d45d6782af22cbd1850a3f4e1f"],"allocate_seed_to_pond(p_agreement_id uuid, p_pond_id uuid, p_quantity bigint)":["a542a711363b40ef03feed5609193ab8"],"generate_farmer_cycle_report(p_farm uuid, p_cycle_ids uuid[], p_saved_id uuid)":["cec6b2bd94182f3c91d51aab17c2859c"],"set_inventory_product_archived(p_farm uuid, p_product uuid, p_archived boolean)":["7d55cc31f6c44232847cca0079b317af"],"save_other_expense_inputs(p_pond uuid, p_crop uuid, p_date date, p_entries jsonb)":["1c0f0d99280bde5d9d3cdd7447cbc1e6"],"review_buyer_join_request(p_request_id uuid, p_approve boolean, p_review_note text)":["48673db47f3c5e89aa86a52e6019f4d3"],"store_edit_history_before_lifecycle(p_farm uuid, p_offset integer, p_limit integer)":["875a8257967446c8fee182fb8c53f8c5"],"community_report(p_question_id uuid, p_answer_id uuid, p_reason text, p_details text)":["fcce0f6686f896dadebbf47a33195935"],"save_farmer_report_selection(p_farm uuid, p_name text, p_cycle_ids uuid[], p_id uuid)":["e6f62a55fec60a37daa37b11c412698c"],"review_hatchery_join_request(p_request_id uuid, p_approve boolean, p_review_note text)":["63ff329e0e6d4cda2b0bb6f6a5a6ccb0"],"get_store_edit_history_before_categories(p_farm uuid, p_offset integer, p_limit integer)":["de5c985214d2585e8ea2a07b7b198c76"],"pond_preparation_record_allowed(p_pond uuid, p_preparation uuid, p_crop uuid, p_date date)":["03829403d9a99a48eaa0d508c308d629"],"community_delete_own_post(p_question_id uuid, p_answer_id uuid, p_expected_revision integer)":["b08cf1706f8b7ccce2d9b01b2d085892"],"delete_store_removal(p_request uuid, p_farm uuid, p_removal uuid, p_expected_revision bigint)":["7a052a631f9d6283d6ffa56f68f236a4"],"community_add_answer(p_question_id uuid, p_body text, p_request_key uuid, p_parent_answer_id uuid)":["748555dd312e24931819e87da8e020fb"],"correct_pond_stocking(p_stocking_id uuid, p_purchased bigint, p_bonus bigint, p_stocking_date date)":["731f3924737ddef5ca19aa27d2374911"],"delete_harvest_observation(p_pond uuid, p_entry uuid, p_expected_revision timestamp with time zone)":["ff83f52e0e3b36c741048acb28eee92c"],"delete_sampling_observation(p_pond uuid, p_entry uuid, p_expected_revision timestamp with time zone)":["c9537d38960148b46bd734d35159efb8"],"remove_inventory_stock(p_request uuid, p_farm uuid, p_product uuid, p_quantity numeric, p_unit text)":["637d4caf62dde1177307f5f6e2140b9f"],"save_current_reference_price_batch(p_species species, p_market text, p_expected jsonb, p_rows jsonb)":["2de846ff4c7ad49e42205d7e9cfedaf8"],"save_inventory_treatment(p_request uuid, p_pond uuid, p_date date, p_product uuid, p_quantity numeric)":["e2d099b734ed0e31bc2e8b72354067eb"],"community_create_question(p_title text, p_body text, p_topic text, p_request_key uuid, p_photos text[])":["7014843cf6cec4d4bea1ad625df91d6b"],"delete_other_expense_input(p_pond uuid, p_crop uuid, p_entry uuid, p_revision timestamp with time zone)":["cbfe89d9e453b14373eb2f238728b976"],"community_feed(p_search text, p_topic text, p_filter text, p_offset integer, p_limit integer, p_id uuid)":["43c6606e2e99752fd329ddf1e3ce8683"],"delete_feeding_tray_observation(p_pond uuid, p_entry uuid, p_expected_revision timestamp with time zone)":["98684fd0ee6f7cc946096032fdc714e5"],"get_pond_activity(p_farm uuid, p_before_at timestamp with time zone, p_before_key text, p_limit integer)":["0d25ec61e5785785e56a456a961d020a"],"delete_store_purchase(p_request uuid, p_farm uuid, p_entry uuid, p_kind text, p_expected_revision bigint)":["e2c1c794374f48aa1a5f7e07a76b9b55"],"get_store_activity(p_farm uuid, p_before_at timestamp with time zone, p_before_key text, p_limit integer)":["f4d6788187f9e5ec15d7e9e0a396eac8"],"save_reference_price_batch(p_species species, p_date date, p_market text, p_expected jsonb, p_rows jsonb)":["625af5fc2b8565c61be7edba654f3445"],"create_pond_with_location(p_pond jsonb, p_total_pl_price numeric, p_transportation_other_expenses numeric)":["20053ea86fca6ed309c1d795dbcd4c20"],"update_platform_settings(p_max_count_age_days integer, p_feed_average_days integer, p_feature_flags jsonb)":["1ee63c062cc9eadaa0f90160d7dd2181"],"submit_harvest(p_harvest_id uuid, p_count numeric, p_weight_kg numeric, p_price_per_kg numeric, p_notes text)":["3a64dd0b14ebf9ca44daccddc398619a"],"create_pond_with_initial_costs(p_pond jsonb, p_total_pl_price numeric, p_transportation_other_expenses numeric)":["3575d85050ad486da866ae012a7c32a8"],"create_pond_with_location_text(p_pond jsonb, p_total_pl_price numeric, p_transportation_other_expenses numeric)":["8455ca4f006222abe54875b8d1a1d996"],"start_quick_cycle_with_costs(p_pond_id uuid, p_total_pl_price numeric, p_transportation_other_expenses numeric)":["414df843e3c335b72442a5c02b669f77"],"preview_nursery_shift(p_source_pond_id uuid, p_destination_pond_id uuid, p_shifted_pl bigint, p_shift_date date)":["84889285414ecb0772813675707dd0db"],"delete_pond_record_entry(p_pond uuid, p_feed boolean, p_entry uuid, p_expected_revision timestamp with time zone)":["6b9dd13720b112b2e72652b8228c9d39"],"record_daily_feed(p_pond_id uuid, p_feed_date date, p_feed_product_id uuid, p_sessions numeric[], p_total numeric)":["92ba869a6fe582ed3b76e132999b00db"],"create_pond_with_boundary_location(p_pond jsonb, p_total_pl_price numeric, p_transportation_other_expenses numeric)":["0e53b0c65fa51016d861187bb4222a9d"],"save_farmer_report_selection_with_filters(p_farm uuid, p_name text, p_cycle_ids uuid[], p_filters jsonb, p_id uuid)":["6c5be4949a11b728ea0e38f6a36f10a5"],"visible_pond_activity_value(v jsonb, prices boolean, see_source boolean, see_destination boolean, destination text)":["34756274028eeab1d79a0cfb06971490"],"append_store_activity(p_key text, p_farm uuid, p_type text, p_at timestamp with time zone, p_actor uuid, p_name text)":["f08a3fb4f5ca5fa8fb7f018c3842b1b0"],"delete_daily_report_observation(p_pond uuid, p_kind text, p_entry uuid, p_expected_revision timestamp with time zone)":["31abdcc796a74921155ad053f67c91ae"],"set_store_purchase_blocked(p_request uuid, p_farm uuid, p_receipt uuid, p_blocked boolean, p_expected_revision bigint)":["8b675a388a7798e5d1716d7c0af7cb58"],"resolve_legacy_pond_record_crop(p_pond uuid, p_day date, p_created timestamp with time zone, p_initial_expense boolean)":["11bc0b9288470db1923b10112b388b1b"],"publish_harvest_opportunity(p_pond_id uuid, p_count numeric, p_biomass numeric, p_date date, p_details text, p_buyers uuid[])":["f3b3a03003c3c511725c97b607d12110"],"remove_inventory_stock_dated(p_request uuid, p_farm uuid, p_product uuid, p_quantity numeric, p_unit text, p_record_date date)":["5dae674efc6b5e8227a890067e46b934"],"community_edit_post(p_question_id uuid, p_answer_id uuid, p_body text, p_expected_revision integer, p_title text, p_topic text)":["9ae3b6d662fcc1491d375a1caa81f1d7"],"remove_store_pl_record(p_request uuid, p_farm uuid, p_date date, p_quantity bigint, p_each_price numeric, p_total_price numeric)":["8d13702552307b24f9b242cff4795392"],"save_safety_event(p_id uuid, p_title text, p_summary text, p_dos text[], p_donts text[], p_published boolean, p_sort_order integer)":["5ad8a8d498afcc41781d6baa77c53893"],"shift_store_stock_snapshots(p_product uuid, p_at timestamp with time zone, p_sequence bigint, p_delta numeric, p_including boolean)":["fbe32e42d17e3d0353356641cd310a7e"],"edit_pond_details(p_pond_id uuid, p_name text, p_area numeric, p_area_unit text, p_depth numeric, p_depth_unit text, p_location_text text)":["7ac9324f2a01b35121f932771f571f96"],"save_sampling_observation(p_pond uuid, p_entry uuid, p_date date, p_count numeric, p_notes text, p_expected_revision timestamp with time zone)":["f7057a7c28568b8b6e5056c685cf4efa"],"shift_nursery_crop(p_request_id uuid, p_source_pond_id uuid, p_destination_pond_id uuid, p_new_pond jsonb, p_shifted_pl bigint, p_shift_date date)":["2c2d28192bbe4bf4e6670c7e8ac6a9c2"],"create_buyer_deal(p_pond_id uuid, p_buyer_id uuid, p_expected_count numeric, p_indicative_price numeric, p_payment_type payment_type, p_notes text)":["3ee28228ac2dcff393d97349e6dc19d3"],"edit_inventory_removal(p_request uuid, p_farm uuid, p_removal uuid, p_quantity numeric, p_unit text, p_record_date date, p_expected_revision bigint)":["4fa02843241af5634a6338d0ea18b5bd"],"record_feed(p_pond_id uuid, p_feed_date date, p_session_number integer, p_feed_product_id uuid, p_quantity_kg numeric, p_session_label text, p_idempotency_key uuid)":["925d2ea52127a3bcb38b88a478e6ad30"],"save_named_feed_record(p_pond_id uuid, p_feed_date date, p_feed_name text, p_sessions numeric[], p_total numeric, p_feeding_time time without time zone, p_notes text)":["065c66cb5d26395d6363b58f710511e8"],"record_pond_stocking(p_pond_id uuid, p_agreement_id uuid, p_supplier text, p_species species, p_purchased bigint, p_bonus bigint, p_stocking_date date, p_request_key uuid)":["57283e1c650455d71c3024dc22da78ff"],"create_farm_invitation(p_farm_id uuid, p_mobile text, p_role member_role, p_pond_ids uuid[], p_permission_level text, p_can_view_financials boolean, p_can_view_market boolean)":["071aaad5fcb1ea63b9a4a45fa3bf9d1b"],"edit_pond_details_with_boundary_location(p_pond_id uuid, p_name text, p_area numeric, p_area_unit text, p_depth numeric, p_depth_unit text, p_location_text text, p_map_boundary jsonb)":["d204f57906a72cc81e2fc753e62a660c"],"save_store_pl_record(p_request uuid, p_farm uuid, p_date date, p_removing boolean, p_purchased bigint, p_bonus bigint, p_each_price numeric, p_total_price numeric, p_transport numeric)":["4f83cfcd7df6a649a22d1a0170138210"],"edit_inventory_purchase(p_request uuid, p_farm uuid, p_receipt uuid, p_quantity numeric, p_unit text, p_total_cost numeric, p_record_date date, p_expected_revision bigint, p_product jsonb)":["99063bf75cc534b8b43a85ce4aef8914"],"submit_review(p_subject_type review_subject_type, p_subject_id uuid, p_source_transaction_type text, p_source_transaction_id uuid, p_rating integer, p_review_text text, p_dimensions jsonb)":["e7315bcc9732ac67f9a98d2d5f90e534"],"save_daily_feed_record(p_pond_id uuid, p_feed_date date, p_feed_product_id uuid, p_sessions numeric[], p_total numeric, p_feeding_time time without time zone, p_fasting boolean, p_notes text)":["8be879da16f05ef7915a4b52a9b2300b"],"create_pond_cycle(p_pond_id uuid, p_request_id uuid, p_total_seed bigint, p_stocking_date date, p_batch_month date, p_check_trays integer, p_hatchery text, p_species species, p_previous_feed_kg numeric)":["21835462f24ea19c120a299d04abda9e"],"save_inventory_feed_record(p_pond_id uuid, p_feed_date date, p_feed_product_id uuid, p_sessions numeric[], p_total numeric, p_feeding_time time without time zone, p_notes text, p_inventory_product uuid)":["4e304cd51cdcf822277a74de56a469d1"],"edit_store_pl_record(p_request uuid, p_farm uuid, p_record uuid, p_date date, p_purchased bigint, p_bonus bigint, p_each_price numeric, p_total_price numeric, p_transport numeric, p_expected_revision bigint)":["34adbdf4ad5f00a35245b9ef8076e2ea"],"save_manual_feed_record(p_pond_id uuid, p_feed_date date, p_brand text, p_feed_size integer, p_price_per_kg numeric, p_sessions numeric[], p_total numeric, p_feeding_time time without time zone, p_notes text)":["0ee1dceaef23f7e483e3b426655fbee0"],"request_seed_purchase(p_farm_id uuid, p_hatchery_id uuid, p_species species, p_purchased bigint, p_bonus bigint, p_unit_price numeric, p_pricing_unit text, p_purchase_date date, p_batch text, p_request_key uuid)":["554224da858156367c7b35e29b67bff5"],"add_inventory_purchase(p_request uuid, p_farm uuid, p_category text, p_name text, p_brand text, p_feed_number integer, p_quantity numeric, p_unit text, p_package_weight numeric, p_package_unit text, p_price numeric)":["a5b3a715ae7b4da1280c52a413cf1815"],"save_daily_feed_record(p_pond_id uuid, p_feed_product_id uuid, p_sessions numeric[], p_total numeric, p_feeding_time time without time zone, p_fasting boolean, p_notes text, p_feeding_date date, \"P_feeding_date\" date)":["a246d835929dde2e79529cdd7ddecd76"],"submit_buyer_join_request(p_buyer_name text, p_contact_person text, p_mobile text, p_location text, p_full_address text, p_registration_number text, p_supports_vannamei boolean, p_supports_tiger boolean, p_notes text)":["6fe257e2eb6adaf832c65ae1a8ffa66c"],"edit_pond_details_with_location(p_pond_id uuid, p_name text, p_area numeric, p_area_unit text, p_depth numeric, p_depth_unit text, p_location_text text, p_pin_latitude double precision, p_pin_longitude double precision)":["32eae5bdb1f17b82b1edc8ce0691579c"],"start_pond_cycle(p_pond_id uuid, p_request_id uuid, p_total_seed bigint, p_stocking_date date, p_batch_month date, p_check_trays integer, p_hatchery text, p_species species, p_previous_feed_kg numeric, p_from_store boolean)":["18e91dea3f6cbb26141a5f1d30e26198"],"submit_hatchery_join_request(p_hatchery_name text, p_contact_person text, p_mobile text, p_location text, p_full_address text, p_registration_number text, p_supports_vannamei boolean, p_supports_tiger boolean, p_notes text)":["2e3590e52bf48ad5504c98e6b4de0179"],"edit_running_pond_cycle(p_pond_id uuid, p_crop_id uuid, p_request_id uuid, p_total_seed bigint, p_stocking_date date, p_batch_month date, p_check_trays integer, p_hatchery text, p_species species, p_previous_feed_kg numeric)":["66cccb22c0040c1f035dc3cf884c6227"],"shift_nursery_crop_with_measurements(p_request_id uuid, p_source_pond_id uuid, p_destination_pond_id uuid, p_shifted_pl bigint, p_shift_date date, p_shifted_weight_kg numeric, p_shrimp_size_value numeric, p_shrimp_size_unit text)":["316272f4bad4df88f68de7384f112e88"],"start_pond_crop(p_pond_id uuid, p_request_id uuid, p_total_seed bigint, p_stocking_date date, p_batch_month date, p_check_trays integer, p_hatchery text, p_species species, p_previous_feed_kg numeric, p_from_store boolean, p_crop_name text)":["057c3f595893800521b9a6e54b694928"],"add_store_purchase(p_request uuid, p_farm uuid, p_category text, p_name text, p_brand text, p_feed_number integer, p_quantity numeric, p_unit text, p_package_weight numeric, p_package_unit text, p_price numeric, p_feed_code text, p_record_date date)":["94452246bf7c1a303867f48f5191a783"],"create_seed_agreement(p_hatchery_id uuid, p_species species, p_purchase_date date, p_purchased_seed bigint, p_bonus_seed bigint, p_price_per_seed numeric, p_pricing_unit text, p_total_packets integer, p_seed_per_packet bigint, p_batch_lot text, p_notes text)":["4cf5281ee43c84fcf60e37683ff9d7c2"],"add_store_purchase_with_notice(p_request uuid, p_farm uuid, p_category text, p_name text, p_brand text, p_feed_number integer, p_quantity numeric, p_unit text, p_package_weight numeric, p_package_unit text, p_price numeric, p_feed_code text, p_record_date date)":["09d0bb4d097890d7e58b6556d6f77a2b"]},"triggers":{"auth.users.on_auth_user_created":["4ce76d90af63eb1fdc268d4fcd980459"],"public.farms.farms_set_updated_at":["301672f9b103337935640144a2688f7e"],"public.ponds.ponds_audit_boundary":["884064b925258d4ea8f1c3ccb6b33eaa"],"public.ponds.ponds_set_updated_at":["ec1359a5d54705b273b1dee5aff80fd5"],"public.ponds.capture_initial_stock":["7b0c83f88a7e4b08a8f3e85f51151417"],"public.ponds.reset_workspace_write":["c9d95be893013a823028d2b6e95d3607"],"public.farms.validate_farm_timezone":["d79aa2636580117ee74872189732a416"],"public.farms.protect_reset_workspace":["6e3606abecf692d1dbe1b300814e6498"],"public.ponds.pond_location_pin_audit":["61181a4d1e2931aaad69c7e4280f86df"],"public.ponds.ponds_validate_boundary":["05d5fd6ad3cfbf9cc4e919bc6185e227"],"public.count_samples.keep_record_pond":["9609158dccbbb175fdd4b773edc8369f"],"public.reviews.reviews_set_updated_at":["d4a3cf21f0214942edfb950e41deb004"],"public.ponds.pond_location_pin_touched":["65b5f1890a8903aab4b55941783f0085"],"public.ponds.zzz_capture_pond_activity":["61d841690f035fe27af430e7e4b5a280"],"public.harvests.harvests_set_updated_at":["48aa4f4a09dd5b32651f1ecfb44c9494"],"public.profiles.profiles_set_updated_at":["281c1755d3f004d26745b890a38649af"],"public.audit_logs.store_activity_capture":["3b6c5d0caf7eafe7e36578ecf394aa28"],"public.audit_logs.store_activity_details":["22e6b188a55b47e1ca159f7dd9da1859"],"public.buyer_profiles.buyer_mobile_valid":["194941b610b8e869a97012bcde9ca576"],"public.count_samples.nursery_count_start":["1c6380fe6b9711383129dd2913f69645"],"public.farms.clear_deleted_farm_metadata":["67e291898afbbb0316c9fc1f30b51dbb"],"public.ponds.remember_farm_record_origin":["ce5a384f9aa2bafe4cc8bc7599cb33ee"],"public.count_samples.zz_sampling_revision":["910e9e0accebfd97c40afee06607d6a7"],"public.ponds.pond_location_boundary_audit":["2ecfaaaf490a64e80164718989f21302"],"public.ponds.revoke_inactive_pond_sharing":["bbf25cd1ec52f4f7300715a132be1f98"],"public.count_samples.reset_workspace_write":["42544c2bd4c96ab8198d8a4a45d219b4"],"public.harvests.nursery_deal_harvest_start":["97eabd39e3abaaa28b34a9e7b951b6ec"],"public.store_pl_records.store_lifecycle_pl":["625ead0d4fa1f157ead21bd4bdff9935"],"public.harvests.remember_farm_record_origin":["423cc55b2754b80f6315358f7323ef78"],"public.pond_feed_entries.nursery_feed_start":["dc051fc4707adebd1f39c96a8c3db11d"],"public.count_samples.a_bind_feed_record_crop":["98249a0c5a9518dd6ab31e91c1f9aac0"],"public.inventory_usage.reset_workspace_write":["2df20c6dbfa8f27a8b3b1872d23582e8"],"public.manual_expenses.nursery_expense_start":["7c47c62752c8c646355f928c4f0618c6"],"public.manual_expenses.reset_workspace_write":["ad98f8fffc4a02dea9b789c5570ace5d"],"public.ponds.pond_location_boundary_validate":["5fca62c65adc76bc15a30e8d885a8a1c"],"public.ponds.prevent_duplicate_pond_identity":["d77a6dc9c9395574ef4895e213d8bc35"],"public.buyer_deals.buyer_deals_set_updated_at":["cdb1f6a5fb09458c622b68b4ef390623"],"public.pond_crop_cycles.reset_workspace_write":["c514674b6bf4797970ff53486a89309e"],"public.pond_feed_day_details.keep_record_pond":["639937491fbbd6f9791ab48a7a6bdec3"],"public.pond_feed_entries.inventory_feed_guard":["8df7117cc06ca35d39b9fa0b937c5a2f"],"public.pond_feed_entries.store_lifecycle_feed":["7f151a2c6bb6061beb433ab2daffd6c6"],"public.pond_tray_checks.reset_workspace_write":["06b08fb12b0b4df53d421395a408fe96"],"public.pond_water_reports.nursery_water_start":["c028ea3ed236cc5ba35203abf6f5881f"],"public.store_pl_records.capture_store_pl_cost":["ee924545b63858e1019363f37ee96662"],"public.store_pl_records.reset_workspace_write":["162cf20b1dd6a02a8a53ec839f39c2e6"],"public.buyer_deals.remember_farm_record_origin":["f5270fb6e0866be2ad7b5b9f6c48af7c"],"public.count_samples.zzz_capture_pond_activity":["01ea7bf6321e552378ebc23e317bda15"],"public.harvests.capture_pond_cycle_record_link":["b98bcf5c4faac26e7ae86c0addec430f"],"public.pond_crop_cycles.set_cycle_registration":["8de70fd778854ed0fa3e38400d84894f"],"public.pond_feed_entries.reset_workspace_write":["a8a9e5285e934dbfa04b096bc611a956"],"public.store_pl_records.store_activity_capture":["ee30afb24d7975e2deb5ac642aed1851"],"public.store_pl_records.store_activity_details":["ef57713d2941986a65785eb00497d23a"],"public.buyer_prices.buyer_prices_set_updated_at":["0e88498a28102ef951b504fb1be454f5"],"public.count_samples.pond_count_refresh_biomass":["f2e1b79c761733759bc89ee31c95d043"],"public.count_samples.require_stocking_for_count":["a3aa85081988dd20a008ee09f404e7ff"],"public.count_samples.validate_count_sample_date":["0d4197b7aad5ffe8a9cfc576e7c69fcd"],"public.farm_members.farm_members_set_updated_at":["e8f517469f87051862b1fed36c7a63c7"],"public.farm_members.remember_farm_record_origin":["4b4c1a64a02d42ecc469ca6f8adb444c"],"public.inventory_products.reset_workspace_write":["80addd9c7c6aae62d1e010800a001c6e"],"public.inventory_receipts.reset_workspace_write":["a685a0a65c3cafa60f1a49bff54a43bb"],"public.inventory_removals.reset_workspace_write":["ddcf02738f2c7cd14b576dace4af41ee"],"public.manual_expenses.protect_store_pl_expense":["656e6e6c04bf52af47273cef5524b072"],"public.pond_vibrio_reports.nursery_vibrio_start":["24a1d57595a5499e3401b49d71720661"],"public.pond_water_reports.reset_workspace_write":["1a5fff7100532bd907d28553dba08fb4"],"public.pond_water_reports.validate_quick_record":["2cd407ff13f459ecd067b5f3e0a252cc"],"public.ponds.prevent_duplicate_active_pond_name":["d8fa24884473e90f980a2f2670ff8d95"],"public.count_samples.remember_farm_record_origin":["d68a49615a254d0b03c059a98b22869e"],"public.inventory_products.store_activity_product":["d3c7f69958019583f2b129ffc32d75c7"],"public.inventory_receipts.store_activity_capture":["ef2818c5817d8fd9dc7c0b0947e2ae52"],"public.inventory_receipts.store_activity_details":["4431f6713863a131bba8e6af52238ea7"],"public.inventory_removals.store_activity_capture":["4780cca5f10b413f371572619c4308ea"],"public.inventory_removals.store_activity_details":["270247e961410e0e9d16b913740bfcf0"],"public.manual_expenses.zzz_capture_pond_activity":["148b1627ecf373ebc0d18df535927c6f"],"public.pond_crop_cycles.assign_pond_cycle_number":["22f84078eadc5674e2aad2176b16d87d"],"public.pond_crop_cycles.zz_bind_pond_preparation":["24f6decc7f6605cf8f69bd127b8ca970"],"public.pond_cycle_counters.reset_workspace_write":["eb0ad226074ff76a0a86fa8c2a25864f"],"public.pond_feed_entries.a_bind_feed_record_crop":["eeb86a6c6e2ae531e730e0cb0fbde47d"],"public.pond_seed_stockings.one_stocking_per_crop":["1a2aded243653bd7e9dea0dbc990cf0f"],"public.pond_seed_stockings.reset_workspace_write":["8d01d5ab3fe1ad0c3ef4b8b6a3c6fbfb"],"public.pond_vibrio_reports.reset_workspace_write":["385e19fcdff91461772742024f637ba1"],"public.ponds.remember_deleted_farm_record_origin":["7a65a32020c65ce431fa36728a20bcbd"],"public.store_pl_records.remember_pl_purchase_use":["e30ba45081397c8f113180f6c3c2d603"],"public.count_samples.count_samples_set_updated_at":["6c840702478d895375ab5054a7e902ce"],"public.farm_reset_requests.store_activity_capture":["5d62084b3a05d14a79040b519071bab8"],"public.farm_reset_requests.store_activity_details":["172c2341f0e51bb580e4c78b5d1dc664"],"public.feed_products.feed_products_set_updated_at":["11733a0b8e992007d9b391f0845458ad"],"public.inventory_products.normalize_store_variant":["2fcb4ca0fc368c7e5384795eff446e71"],"public.inventory_receipts.inventory_restock_total":["8ba7f738c23fe0027463e6c07c0e1d80"],"public.inventory_receipts.store_lifecycle_receipt":["6fa16fefa7750deab6b1095d09b07156"],"public.pond_crop_cycles.zzz_capture_pond_activity":["745e65fdb93a3e2fa1a725aa5871b593"],"public.pond_harvest_records.nursery_harvest_start":["52af75a3cc5bb1cc7c745c8132635b72"],"public.pond_harvest_records.reset_workspace_write":["58f6400372ccc13390c70408149d97ae"],"public.pond_harvest_records.validate_quick_record":["03c4fbb630f7959ff806edcbcb05e2b4"],"public.pond_tray_checks.zzz_capture_pond_activity":["b137c72e9b1d4889a205c4c5db5bed60"],"public.pond_vibrio_reports.validate_vibrio_report":["02c7f682ad788419f2c973b28af238f8"],"public.store_pl_records.store_pl_record_immutable":["4160617cb2df3585b1b3daf8da4e7a72"],"public.count_samples.invalidate_sampling_estimates":["80a4f39ff75a27ff06990fc8bbec5a77"],"public.harvest_invites.remember_farm_record_origin":["ed5e855f8fbffce1dad9fcb172e9b28e"],"public.inventory_usage.remember_farm_record_origin":["3afe42b3f3a309fcb6505fb9bcd12dea"],"public.manual_expenses.remember_farm_record_origin":["32820ef0616c536b4a27e7aa477c9157"],"public.pond_feed_day_details.reset_workspace_write":["9224a824da5be16c88bd8d53f67843fd"],"public.pond_feed_entries.pond_feed_refresh_biomass":["006ba5b29c9cfeba60024cba6273cb6b"],"public.pond_feed_entries.require_stocking_for_feed":["a634da3e19422cef950970a9bfd10cc7"],"public.pond_feed_entries.zzz_capture_pond_activity":["7c2e874e78f9d7f32f3189795aecf787"],"public.pond_metric_snapshots.reset_workspace_write":["4ddde67ffb61f46b1ce78cbea431431d"],"public.seed_agreements.remember_farm_record_origin":["38816f955b2aa850dab4f11e04e4fc14"],"public.store_pl_records.store_activity_edit_values":["f164f23a5d64ff92330460d2c714ef8e"],"public.buyer_profiles.buyer_profiles_set_updated_at":["a258358133e2850c37a8b3ce3650e631"],"public.count_samples.capture_pond_cycle_record_link":["4cdcea4f83f410d69bcbf6e81576f68c"],"public.farm_invitations.remember_farm_record_origin":["8b2d4efabfb09d2f6edd678c35537a78"],"public.harvest_messages.remember_farm_record_origin":["650f02db0ac2afa3d0d1ae55d8372b3d"],"public.harvests.remember_deleted_farm_record_origin":["9d7dd6e45e79d63ecaad2ed382439774"],"public.inventory_usage.zz_store_usage_purchase_date":["066896e6cdde7ec0fc43c5785aa9dc39"],"public.manual_expenses.a00_pond_preparation_context":["0f047d385913c4b810bf5798867c14d4"],"public.manual_expenses.validate_daily_other_expense":["dbd2904d4c468c84938da19d6be5aa19"],"public.manual_expenses.zz_reconcile_nursery_expense":["d40c21ed353424b97be27726d02702b4"],"public.pond_crop_cycles.remember_farm_record_origin":["0c813a99f6ab13685858d9fad985b78a"],"public.pond_feed_day_details.nursery_feed_day_start":["55ea12a97944e452d937a8596746163c"],"public.pond_feed_entries.protect_inline_feed_ledger":["fc9128d4d644de976c7056d03a864887"],"public.pond_feed_entries.require_store_feed_product":["2b280b80fee6a1ee77418572ab07499d"],"public.pond_tray_checks.remember_farm_record_origin":["64b2be3d00e4d03f5e4b22cb090b06ff"],"public.pond_water_reports.zz_guard_daily_lab_report":["d8e4469092cb9d52a174b1747d0fda41"],"public.pond_water_reports.zzz_capture_pond_activity":["e730cf6ee6359d056fa922b1e23dd2d2"],"public.store_pl_records.remember_farm_record_origin":["4570c294787fe07921ea2a31ba32939c"],"public.inventory_products.store_lifecycle_definition":["5081ed12f714e277ea5e05517548278b"],"public.inventory_receipts.store_activity_edit_values":["c1c8783ae884f233a2470d9e96af680b"],"public.inventory_removals.store_activity_edit_values":["4c9b03e28ab011f9639df7da1e8977d4"],"public.pond_feed_day_details.a_bind_feed_record_crop":["9209b41db423a4dfa98993f35d51b011"],"public.pond_feed_entries.remember_farm_record_origin":["f61076b4210baf832bb88a93ff234018"],"public.pond_preparations.remember_farm_record_origin":["07286c22e12cfdab8fa20346bd513944"],"public.pond_seed_stockings.zzz_capture_pond_activity":["ea0a25ac18556b3d3b5fba5269d238d5"],"public.pond_tray_checks.prevent_deleted_tray_restore":["ad2563886fbf337abe89a83208324e14"],"public.pond_vibrio_reports.zz_guard_daily_lab_report":["a2ec15761dd7461b2a6de42c6b2ed183"],"public.pond_vibrio_reports.zzz_capture_pond_activity":["c1a34caacce12b92c96a74e73c45801f"],"public.community_answers.community_lock_replied_posts":["125ec51d7f65a155d39881643ce31557"],"public.harvests.zzz_protect_pond_cycle_history_record":["183917c95849c256e7d615b674118a51"],"public.inventory_products.remember_farm_record_origin":["717090f56289dd8b326196312d0a5c7d"],"public.inventory_receipts.inventory_addition_snapshot":["e97e69886d3a1f5e8f3b49ed8b7f4165"],"public.inventory_receipts.remember_farm_record_origin":["1f5c40e1965d13c91dccba5ac0ecb969"],"public.inventory_removals.remember_farm_record_origin":["d5c1a9785e46a1258b91eb553a88135d"],"public.manual_expenses.capture_pond_cycle_record_link":["ca17ae5a9b601f11f8e3ae930624a742"],"public.pond_application_entries.reset_workspace_write":["3a9d52cb48c3d0e58519dc6d74732a0b"],"public.pond_growth_observations.reset_workspace_write":["2d31244f43af2d07bf1a44e91436c722"],"public.pond_harvest_records.zzz_capture_pond_activity":["e27bb929b2f07efd6621fa837066d64f"],"public.pond_water_reports.remember_farm_record_origin":["303db78f25d66b18921983ea67531a5e"],"public.seed_agreements.seed_agreements_set_updated_at":["3d309f0d6a1b3ff1d5f49424b080a683"],"public.buyer_deals.remember_deleted_farm_record_origin":["86cc9b50b2e3f5a5bd61b6a9af3b93ee"],"public.harvest_submissions.remember_farm_record_origin":["f9e05b2ed87bf9aca15906e463376d0f"],"public.pond_feed_day_details.validate_feed_day_details":["3d648a9630e4cee0b58e2a312dff4d24"],"public.pond_feed_day_details.zzz_capture_pond_activity":["fcfda05349af004820460b8116ac2315"],"public.pond_seed_stockings.remember_farm_record_origin":["3ebe3c6a0e952034e6ac2d4758d1b92a"],"public.pond_vibrio_reports.remember_farm_record_origin":["d5639c357657faff57dd8817f27c3c6f"],"public.pond_water_reports.a00_pond_preparation_context":["dec8c4f5eedcdc754ff7d3746199a7d7"],"public.store_lifecycle_requests.store_activity_capture":["51bace20591a94d7a218ce0d225ea987"],"public.store_lifecycle_requests.store_activity_details":["5ba5b496049168d95b18eecfeb41057e"],"public.store_purchase_deletions.store_activity_capture":["dd89e6a9070e4cb6c54e918fa4f23768"],"public.store_purchase_deletions.store_activity_details":["424804cd18e278a6d48e11c724fbbd00"],"public.farm_invitations.farm_invitations_set_updated_at":["bdd14fe58cb18f4ddbd7d9002da1b5b6"],"public.farm_members.remember_deleted_farm_record_origin":["a5a25a0b09ff46da39586058b35fa217"],"public.inventory_allocations.store_lifecycle_allocation":["01452f2544e9504ef0198fc7db164c1d"],"public.inventory_receipts.track_store_product_selection":["d4a7f9270d3502667ec07b832148dcb3"],"public.pond_application_entries.nursery_treatment_start":["82f5be47c7ed6a3da5ca57c1f58d31dd"],"public.pond_feed_entries.capture_pond_cycle_record_link":["134a262ac187c682323b67fa5ce77781"],"public.pond_feed_entries.prevent_deleted_record_restore":["f19ae21b0a6cad05c51afe9ada3c766a"],"public.pond_harvest_records.remember_farm_record_origin":["a8e9ed6fea2e5f03e17a9133a6d712b4"],"public.pond_nursery_transfers.inherit_nursery_crop_name":["e102e414aa0be518ecb931770c2cf773"],"public.pond_nursery_transfers.nursery_batch_inheritance":["e1660ab25eaf3dd5bd208e9391b652b6"],"public.pond_nursery_transfers.zzz_capture_pond_activity":["222d59434c5c71cfc87b75565f096b5f"],"public.pond_vibrio_reports.a00_pond_preparation_context":["9e4610353a95c1f85e0211fc8b1d5180"],"public.store_entry_edit_requests.store_activity_capture":["75b81e38ddd9c95886749220666c44c2"],"public.store_entry_edit_requests.store_activity_details":["dee65715c43552b309c24e6915de1b0f"],"public.count_samples.remember_deleted_farm_record_origin":["956765d49176cb84eeaba38936631eca"],"public.harvest_finalizations.remember_farm_record_origin":["9b6162c19b9d5ea3f2ee7105a841f3f5"],"public.harvest_opportunities.remember_farm_record_origin":["b9c5dd6de8bbc8eb4a29c829b6552192"],"public.inventory_allocations.remember_farm_record_origin":["0933d0a1e27ccda07f5806aa0f13953f"],"public.inventory_products.store_activity_product_details":["7b65f6fbfbcdef5194113e0a51eb850b"],"public.inventory_receipts.zz_store_receipt_purchase_date":["c83aacfb995aff16258e9fcd6d135144"],"public.pond_crop_cycles.bind_initial_pond_cycle_expenses":["1682fee1094bc828ce844b51a638121f"],"public.pond_crop_cycles.revoke_closed_pond_cycle_sharing":["e6025fb163dae654c3e2fdb6401ef93a"],"public.pond_harvest_records.zz_guard_harvest_observation":["cb8456fb0384b6652a31107f20470a7d"],"public.pond_metric_snapshots.remember_farm_record_origin":["9eda0e041e0ddf5cfc3e51e434e2df3d"],"public.pond_seed_stockings.attach_store_pl_stocking_cost":["dbb5d8b0206b4c442d39e315ba599930"],"public.seed_pond_allocations.remember_farm_record_origin":["e278e8ce9ceacd7f9c925a8977a90a75"],"public.hatchery_profiles.hatchery_profiles_set_updated_at":["08a7802470054d0ce9c39d75c85ed54b"],"public.inventory_receipts.remember_inventory_purchase_use":["fe6c1847fddab6abdec12f00fdff8022"],"public.pond_application_entries.inventory_treatment_guard":["76c49c1b801eab31d05d20124442e96d"],"public.pond_application_entries.store_lifecycle_treatment":["e8cb03d57ab98e60202d0979eef29fb8"],"public.pond_application_entries.validate_treatment_record":["66ef32b5f51f5c10cd1a56bb07e6ed69"],"public.pond_application_entries.zzz_capture_pond_activity":["4bc393a44ea06baaf35e3cc5de2f8a20"],"public.pond_cycle_edit_requests.pond_cycle_edit_immutable":["fd22e3a153193105791a856403c9031a"],"public.pond_feed_entries.pond_feed_entries_set_updated_at":["89012d6823325acb8e9d352146159b96"],"public.pond_nursery_transfers.remember_farm_record_origin":["45c0dc9470f60d5a04bd9a9b3cdb5925"],"public.pond_tray_checks.validate_feeding_tray_observation":["5d818a0a4aec57fd1f2b734acc8ef9cc"],"public.count_samples.zzz_protect_pond_cycle_history_record":["3fd2e4f86852b6faaf53b152fd12037c"],"public.harvest_invites.remember_deleted_farm_record_origin":["20a59babe7d8e8e54057352743f8031f"],"public.inventory_usage.remember_deleted_farm_record_origin":["59d3fac72199a438936778bf224fb362"],"public.manual_expenses.remember_deleted_farm_record_origin":["accadb36621afa66e744d245d2c750c8"],"public.pond_water_reports.validate_water_report_parameters":["fd478ed741251039d5f83a06364df608"],"public.seed_agreements.remember_deleted_farm_record_origin":["7726e9ff2052254420861bcaa9dd834a"],"public.store_pl_cost_movements.remember_farm_record_origin":["4e3223fb82c992e3236275f7fcb8a23d"],"public.farm_invitations.remember_deleted_farm_record_origin":["53f099c1a79eecd7ce809273cdc3bcce"],"public.farmer_report_selections.remember_farm_record_origin":["13a10e604833c31c7622dd40dfbc71af"],"public.harvest_messages.remember_deleted_farm_record_origin":["89e41bafbf07acfc89a862519a0d9e77"],"public.pond_application_entries.remember_farm_record_origin":["a92243b5cddd33eea3b7ef12b882b255"],"public.pond_crop_cycles.remember_deleted_farm_record_origin":["375d61f9bfe5c5a798fa7d45508c66ed"],"public.pond_cycle_edit_requests.remember_farm_record_origin":["9b27baeb885f638fc84a8d69facfcd64"],"public.pond_feed_day_details.capture_pond_cycle_record_link":["a1ec1376b8723d97a22a8f4d1c5f1503"],"public.pond_growth_observations.remember_farm_record_origin":["921783473b731850f4edaabf9f9bdf19"],"public.pond_tray_checks.remember_deleted_farm_record_origin":["1270b28af73fef1627815217700820b7"],"public.store_lifecycle_requests.remember_farm_record_origin":["0a35758efa7e09bf665c21d97e1ccc65"],"public.store_pl_records.remember_deleted_farm_record_origin":["cc492c9df1b8d88f96bcacf418579dba"],"public.farm_member_pond_access.validate_farm_pond_assignment":["b0f9b5e5adc9a76b333ce44dacbe8a95"],"public.manual_expenses.zzz_protect_pond_cycle_history_record":["a40c84b6b8b8dd50115cb28ff0843107"],"public.pond_application_entries.a00_pond_preparation_context":["ed8e5f062d898178a4506963ec802e6a"],"public.pond_feed_entries.reconcile_nursery_feed_entry_change":["f7ba2583730dbedcda5da8270cf8e329"],"public.pond_feed_entries.remember_deleted_farm_record_origin":["310f13d60f1e8a8b1186366e449a0b93"],"public.pond_preparations.remember_deleted_farm_record_origin":["1ade35b614abf06b45c12d53451fae1f"],"public.reference_shrimp_prices.reference_price_list_tracking":["14705549233563af5c9154eea7b9d6c4"],"public.store_entry_edit_requests.remember_farm_record_origin":["402597a0667b64d48eaaea1d18d1b8ae"],"public.store_pl_records.prevent_deleted_store_purchase_reuse":["eb69523b15705b81b3ff91c2c1d765c8"],"public.store_pl_removal_requests.remember_farm_record_origin":["c65738353a0f3b57c62ca7ed6c630176"],"public.inventory_products.remember_deleted_farm_record_origin":["b9c34d80343946120693a3bfb0e31ec4"],"public.inventory_receipts.remember_deleted_farm_record_origin":["b8f929b7a3654bb283af86aac8ad05b3"],"public.inventory_removals.remember_deleted_farm_record_origin":["b479b02e6e61bbe5956af85193a534fb"],"public.pond_feed_entries.reconcile_nursery_store_entry_change":["bae80a515f88f19619fd947a499a4343"],"public.pond_tray_checks.zzz_protect_pond_cycle_history_record":["459bea8547c12f13e64786fa99a57766"],"public.pond_water_reports.remember_deleted_farm_record_origin":["76b15735ec3ac056d2777a3943758a84"],"public.harvest_submissions.remember_deleted_farm_record_origin":["cb5604c561d9c3251cc015f581adac26"],"public.inventory_allocations.zz_store_allocation_purchase_date":["ec565006d2e0e77f9065ac20d81e4ba4"],"public.inventory_receipts.inventory_product_restore_with_stock":["8f833c7e6e8263f2959c636081023e66"],"public.inventory_receipts.prevent_deleted_store_purchase_reuse":["6af215d646c8338730b86cb288004b89"],"public.pond_application_entries.capture_pond_cycle_record_link":["c082613f847c71a606a0fa344510fff4"],"public.pond_application_entries.prevent_deleted_record_restore":["631940a6a0080a5f224721ea4571c026"],"public.pond_feed_entries.zzz_protect_pond_cycle_history_record":["5e0ef3e11847d60d09ee35c5ce96f5ec"],"public.pond_seed_stockings.remember_deleted_farm_record_origin":["ba63e5b9a77fc37dcc69f8070e845c29"],"public.pond_vibrio_reports.remember_deleted_farm_record_origin":["54c34394546831e1269d12b1e45d4b45"],"public.pond_application_entries.require_store_treatment_product":["ee543fdda30075279f2670284a3eb436"],"public.pond_harvest_records.remember_deleted_farm_record_origin":["ee37c305ed00fb5bf79bf6f6a3a321b4"],"public.pond_water_reports.zzz_protect_pond_cycle_history_record":["5307eb2e5f4061af2ce53d122d91fb5d"],"public.store_pl_cost_movements.store_pl_cost_movement_immutable":["c44832d5425498ed51f41560e59b98bb"],"public.harvest_finalizations.remember_deleted_farm_record_origin":["6d30bff58f4e62fade745afdcbb66d99"],"public.harvest_opportunities.remember_deleted_farm_record_origin":["13318503e084e092f4b33ee901b83f1e"],"public.inventory_allocations.remember_deleted_farm_record_origin":["f770921ed37dc700773b7ca5b393afc8"],"public.inventory_removal_allocations.remember_farm_record_origin":["30d6741ceba89df75cfc63e3fd560e7f"],"public.pond_application_entries.require_stocking_for_application":["58a806c86d3fa69c2c3fa069ea409883"],"public.pond_application_entries.set_pond_application_recorded_at":["fe35986f9a5fe110a1e77ae58d30230a"],"public.pond_metric_snapshots.remember_deleted_farm_record_origin":["77087c1d85d6b432bacec56b3e1a8077"],"public.pond_seed_stockings.zzz_protect_pond_cycle_history_record":["6816a18e5b2014e67beb469eeb777479"],"public.pond_vibrio_reports.zzz_protect_pond_cycle_history_record":["fb2bf74a5f9b179c0918a348a39eef7b"],"public.seed_pond_allocations.remember_deleted_farm_record_origin":["799417a750d41e2cda049462915e0f67"],"public.pond_harvest_records.zzz_protect_pond_cycle_history_record":["a4c33d3eef5ec2cd56b892feb0ea2df9"],"public.pond_nursery_transfers.remember_deleted_farm_record_origin":["a40fb8c0c3921fe1bc01231727ba2543"],"public.pond_nursery_transfers.zz_move_preparation_to_nursery_crop":["2e9aebcd14c1f7a53e724bb50db02e92"],"public.pond_feed_day_details.zzz_protect_pond_cycle_history_record":["219162763e66cea6bfb1fdf1caeaf6fc"],"public.store_pl_cost_movements.remember_deleted_farm_record_origin":["3cdcc977b398b50096bdfc8134f26541"],"public.farmer_report_selections.remember_deleted_farm_record_origin":["1e309e93b6ab41407d1dea1599279f0f"],"public.pond_application_entries.remember_deleted_farm_record_origin":["3de20c7f262f009c48a2bcfb278b51bd"],"public.pond_cycle_edit_requests.remember_deleted_farm_record_origin":["f652829050a207a5ef94ff00188ff1f6"],"public.pond_growth_observations.remember_deleted_farm_record_origin":["e0dd6ee655e7b5d25673cec1cd21d9c7"],"public.store_lifecycle_requests.remember_deleted_farm_record_origin":["5bbf8a38f11d8e9fce18619831fe4d5a"],"public.store_pl_removal_requests.store_pl_removal_request_immutable":["b6b7a7e4fe21146cc626af6c37652e74"],"public.pond_application_entries.reconcile_nursery_store_entry_change":["42a749699d795458631f9c4e4d68a84c"],"public.pond_nursery_transfer_allocations.remember_farm_record_origin":["59a6700094b6a23b81927b0a9ea747f8"],"public.store_entry_edit_requests.remember_deleted_farm_record_origin":["9e46fcc51073132f2989de81eb2f8e8e"],"public.store_pl_removal_requests.remember_deleted_farm_record_origin":["ca9fd81f1ba42393c276faea191d4a19"],"public.pond_application_entries.zzz_protect_pond_cycle_history_record":["310de2bff9e9888a4a7ba4d9591fd3bb"],"public.inventory_removal_allocations.store_lifecycle_removal_allocation":["80af8efcf0da2b40b4b2e3e0ab51782d"],"public.pond_application_entries.pond_application_entries_set_updated_at":["0e16da5edf4c8c00475c36a54958e602"],"public.inventory_removal_allocations.remember_deleted_farm_record_origin":["82480aa69840f34691ddf004e1942e35"],"public.application_catalog_items.application_catalog_items_set_updated_at":["cfff44a9d0183d72b61c5f50f71f2386"],"public.pond_nursery_transfer_allocations.remember_deleted_farm_record_origin":["c5173007262a85057c600079efd75fee"]}}'::jsonb; actual jsonb;
 section text; item record; actual_hash jsonb;
BEGIN
 with table_shapes as (
 select c.relname,
  md5(string_agg(concat_ws('|',a.attname,format_type(a.atttypid,a.atttypmod),
    a.attnotnull::text,coalesce(pg_get_expr(d.adbin,d.adrelid),'')),';' order by a.attnum)) shape_hash,
  string_agg(a.attname,',' order by a.attnum) columns
 from pg_class c join pg_namespace n on n.oid=c.relnamespace
 join pg_attribute a on a.attrelid=c.oid and a.attnum>0 and not a.attisdropped
 left join pg_attrdef d on d.adrelid=c.oid and d.adnum=a.attnum
 where n.nspname='public' and c.relkind in ('r','p')
 group by c.relname
), app_functions as (
 select format('%I(%s)',p.proname,pg_get_function_identity_arguments(p.oid)) signature,
  md5(concat_ws('|',p.prosrc,pg_get_function_arguments(p.oid),
   pg_get_function_result(p.oid),p.prosecdef::text,p.provolatile::text,
   array_to_string(p.proconfig,','))) definition_hash
 from pg_proc p join pg_namespace n on n.oid=p.pronamespace
 where n.nspname='public' and p.prokind in ('f','p')
 and not exists(select 1 from pg_depend d where d.classid='pg_proc'::regclass
   and d.objid=p.oid and d.deptype='e')
), trigger_shapes as (
 select n.nspname||'.'||c.relname||'.'||t.tgname name,
  md5(pg_get_triggerdef(t.oid)||'|'||t.tgenabled::text) definition_hash
 from pg_trigger t join pg_class c on c.oid=t.tgrelid
 join pg_namespace n on n.oid=c.relnamespace
 where not t.tgisinternal and n.nspname in ('public','auth')
)
select jsonb_build_object(
 'report_version',1,
 'database_version',current_setting('server_version'),
 'tables',coalesce((select jsonb_object_agg(relname,
   jsonb_build_object('hash',shape_hash,'columns',columns)) from table_shapes),'{}'::jsonb),
 'functions',coalesce((select jsonb_object_agg(signature,definition_hash) from app_functions),'{}'::jsonb),
 'triggers',coalesce((select jsonb_object_agg(name,definition_hash) from trigger_shapes),'{}'::jsonb),
 'extensions',coalesce((select jsonb_object_agg(e.extname,jsonb_build_object(
   'schema',n.nspname,'version',e.extversion))
   from pg_extension e join pg_namespace n on n.oid=e.extnamespace),'{}'::jsonb),
 'migration_history_table_present',to_regclass('supabase_migrations.schema_migrations') is not null
) INTO actual;
 FOREACH section IN ARRAY ARRAY['tables','functions','triggers'] LOOP
  FOR item IN SELECT key,value FROM jsonb_each(expected->section) LOOP
   actual_hash := coalesce(CASE WHEN section='tables' THEN actual->section->item.key->'hash'
     ELSE actual->section->item.key END,'null'::jsonb);
   IF NOT item.value @> jsonb_build_array(actual_hash) THEN
    RAISE EXCEPTION 'BlueTrace schema check failed for %: %. No partial upgrade has been committed.',section,item.key
      USING ERRCODE='55000';
   END IF;
  END LOOP;
 END LOOP;
END $verify$;


NOTIFY pgrst, 'reload schema';
COMMIT;

SELECT 'SUCCESS: BlueTrace database upgrade complete. Existing data preserved.' AS status;
