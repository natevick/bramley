# Rust tests and their Blood ports

These rows are taken from `docs/window-tests.tsv`, which lists every Rust test in every crate. `python3 docs/tests.py RUST_REPO` checks both.

## `ui/tests.rs`

| Rust | Blood, or why not |
|---|---|
| `navigation_pushes_the_route_left_and_back_returns_to_it` | `core: navigation pushes the route left and back returns to it` |
| `artist_routes_parse_and_their_title_never_names_the_artist` | `core: artist routes parse and their title never names the artist` |
| `the_back_stack_keeps_only_the_latest_routes` | `core: the back stack keeps only the latest routes` |
| `a_scroll_waits_in_the_shell_until_a_route_change_or_back_drops_it` | `core: a scroll waits in the shell until a route change or back drops it` |
| `the_queue_toggles_and_focus_search_opens_search_wanting_focus` | `core: the queue toggles and focus search opens search wanting focus` |
| `space_toggles_play_only_when_no_text_field_has_focus` | `bramley: space toggles play only when no text field has focus` |
| `the_artists_list_neither_swallows_space_nor_command_l_nor_types_for_them` | `bramley: the artists list takes neither space nor ctrl l as typing` |
| `holding_space_toggles_once_and_swallows_the_repeats` | `bramley: holding space toggles once and swallows the repeats` |
| `command_l_focuses_search_even_while_typing` | `bramley: control L focuses search even while typing` |
| `the_player_bar_has_no_volume_slider_because_the_system_player_has_no_volume` | does not apply: macOS only: the system player has no volume |
| `a_volume_set_from_the_cli_shows_on_the_slider_in_the_app` | `bramley: a volume set elsewhere shows on the slider` |
| `the_app_applies_command_l_after_the_frame_and_focuses_the_field_next_frame` | `bramley: escape unwinds the field, the help, the overlay and then goes back` |
| `nav_items_and_player_controls_carry_accessible_labels` | `bramley: nav items and player controls carry accessible labels` |
| `typing_then_enter_reaches_the_api_worker_only_when_signed_in` | `core: typing and an open album reach the API once signed in` and `core: signed out, typing or resting never spins the wake schedule` |
| `an_open_album_reaches_the_api_worker_only_when_signed_in` | `core: typing and an open album reach the API once signed in` and `core: signed out, typing or resting never spins the wake schedule` |
| `typing_while_signed_out_never_spins_the_repaint_loop` | `core: signed out, typing or resting never spins the wake schedule` |
| `three_keystrokes_within_300ms_send_one_trimmed_search_after_the_debounce` | `core: three keystrokes within 300 ms send one trimmed search after the debounce` |
| `a_superseded_reply_is_never_shown_whichever_order_they_land` | `core: a superseded reply is never shown, whichever order they land` |
| `results_group_artists_songs_albums_playlists_in_order` | `core: results group artists, songs, albums and playlists in order` |
| `a_song_click_plays_it_and_albums_playlists_and_artists_navigate` | `bramley: a song result plays and the other results open their page` |
| `art_stays_while_shown_and_is_dropped_when_results_are_replaced` | `core: art stays while shown and is dropped when the results are replaced` |
| `art_is_fetched_only_for_visible_rows_of_the_current_results` | `core: art is fetched only for the rows drawn of the current results` |
| `the_dev_search_hook_waits_for_sign_in` | `bramley_dev: the first pass opens the asked view, and the search waits for the sign-in` |
| `signed_out_never_searches_and_clears_what_was_shown` | `core: signed out never searches and clears what was shown` and `bramley: nothing from the library, search or an open album is drawn in the frame signing out arrives` |
| `a_search_that_never_answers_times_out_instead_of_loading_forever` | `core: a search that never answers times out instead of loading forever` |
| `a_cli_search_never_outlives_the_deadline_its_client_was_given` | `core: a command-line search never outlives the deadline its client was given` |
| `a_failed_search_shows_neither_the_term_nor_the_wire_detail` | `core: a failed search shows neither the term nor the wire detail` and `bramley: a search says when it is running, finds nothing or fails, without the term` |
| `the_results_column_keeps_the_full_width_whatever_the_names` | `bramley: result rows all have the full width whatever their names` |
| `an_empty_search_shows_recently_played_albums_fetched_once_and_hides_them_while_typing` | `core: an empty search shows recently played albums, fetched once, and hides them while typing` |
| `a_failed_recent_fetch_is_not_retried_until_signing_in_again` | `core: a failed recent fetch is not retried until signing in again` |
| `result_rows_are_labelled_buttons` | `bramley: results are grouped as artists, songs, albums and playlists, and each row says what it does` |
| `a_queue_row_jumps_to_its_absolute_index_and_the_current_row_does_nothing` | `bramley: a queue row jumps to its absolute index and the current row does nothing` |
| `shuffle_and_repeat_sit_at_the_right_end_beside_the_queue` | `bramley: shuffle and repeat sit at the right end beside the queue and volume sits before them` |
| `the_volume_slider_sits_between_position_and_shuffle_and_shows_the_current_volume` | `bramley: shuffle and repeat sit at the right end beside the queue and volume sits before them` and `bramley: resting on the volume shows its percentage after half a second and leaving takes it away` |
| `dragging_the_volume_slider_sends_the_value_at_most_ten_times_a_second_and_the_final_one_on_release` | `bramley: dragging the volume slider sends at most ten values a second and the final one on release` |
| `the_shuffle_and_repeat_buttons_ask_for_the_next_mode_and_do_nothing_before_a_play` | `bramley: the shuffle and repeat buttons ask for the next mode and do nothing before a play` |
| `a_long_title_and_artist_stay_one_line_each_and_show_in_full_on_hover` | `bramley: a long title and artist stay one line each inside their column` and `bramley: a long title, artist or album name shows in full on hover and a short one shows nothing` |
| `the_footer_says_signed_in_above_sign_out_and_says_nothing_when_signed_out` | `bramley: the footer says signed in above sign out and says nothing when signed out` |
| `the_player_bar_keeps_every_control_apart_and_on_screen_from_phone_to_desktop_widths` | `bramley: the player bar keeps every control apart and on screen from phone to desktop widths` |
| `below_the_compact_width_the_bar_puts_title_and_queue_above_the_transport` | `bramley: below the compact width the bar puts title and queue above the transport` |
| `a_narrow_bar_folds_the_volume_into_an_icon_that_opens_a_slider_popup` | `bramley: a narrow bar folds the volume into an icon that opens a slider popup` |
| `no_bar_width_shows_any_volume_control_on_macos` | does not apply: macOS only: the system player has no volume |
| `an_open_queue_never_leaves_the_content_under_320_it_overlays_instead` | `bramley: an open queue never leaves the content under 336 points, it overlays instead` |
| `the_compact_sidebar_is_a_drawer_that_opens_from_the_menu_and_closes_on_navigation` | `bramley: the compact sidebar is a drawer that opens from the menu and closes on navigation` |
| `the_drawer_state_toggles_and_any_route_change_closes_it` | `core: the drawer toggles and any route change closes it` |
| `no_route_has_overlapping_controls_at_the_minimum_phone_and_small_desktop_sizes` | `bramley: no route has overlapping controls at the minimum, phone and small desktop sizes` |
| `tab_and_arrows_never_reach_egui_focus_outside_a_text_field` | `bramley: outside a text field every key is swallowed so the toolkit never acts on one` |
| `every_bound_key_typed_into_search_fires_nothing` | `bramley: no bound key fires while a text field has focus` |
| `a_focused_slider_or_an_open_popup_keeps_arrows_and_escape_and_taking_is_idempotent` | `bramley: a focused slider or an open popup keeps arrows and escape` |
| `down_arrows_focus_queue_rows_and_play_nothing` | `bramley: down arrows ring queue rows and play nothing and enter plays the ringed one` |
| `the_queue_ring_stays_on_its_entry_as_the_queue_advances` | `bramley: the queue ring stays on its entry as the queue advances` |
| `the_sidebar_and_player_bar_walk_with_j_k_h_l_and_the_bar_is_entered_on_its_first_control` | `bramley: the sidebar and player bar walk with j k h l and the bar is entered on its first control` |
| `a_focused_slider_keeps_its_arrows_but_lets_letters_and_help_through` | `bramley: a focused slider keeps its arrows but lets letters and help through` |
| `the_focus_ring_floats_outside_the_cover_by_a_gap` | `bramley: the focus ring floats outside the cover by a gap` |
| `tab_cycles_regions_skipping_a_closed_queue` | `bramley: tab cycles regions, skipping a closed queue and a hidden sidebar` |
| `esc_unwinds_field_help_overlay_then_back` | `bramley: escape unwinds the field, the help, the overlay and then goes back` |
| `every_back_key_pops_but_backspace_types_in_search` | `bramley: every back key goes back but backspace deletes in search` |
| `enter_in_content_never_dismisses_the_agent_notice` | `bramley: enter in the content never dismisses the agent notice` |
| `transport_help_matches_the_player_bar_labels` | `bramley: the help names the player bar's own controls` |
| `space_help_names_the_player_bars_play_and_pause_buttons` | `bramley: the help names the player bar's own controls` |
| `shift_enter_queues_once_and_plays_nothing` | `bramley: shift enter plays the focused song next, control enter queues it and holding does it once` |
| `typing_transport_characters_into_search_changes_only_the_text` | `bramley: slash focuses search with an empty query and typed shortcuts change only the text` |
| `every_bound_chord_is_taken_and_a_do_chord_queues_its_own_action` | `bramley: every bound chord is taken and a do chord queues its own action` |
| `angle_brackets_arrive_as_key_plus_text_and_a_repeat_does_nothing` | `bramley: angle brackets skip tracks and a repeat does nothing` |
| `holding_greater_than_or_command_right_skips_once_as_egui_winit_reports_it` | `bramley: holding control right skips once` |
| `equals_and_minus_are_taken_as_text_so_every_layout_gets_them` | `bramley: equals and minus are taken as text so every layout gets them` |
| `every_vim_letter_pushes_its_steps_and_is_swallowed` | `bramley: every vim letter pushes its steps and is swallowed` |
| `slash_focuses_search_with_an_empty_query` | `bramley: slash focuses search with an empty query and typed shortcuts change only the text` |
| `g_scrolls_to_the_end_on_list_routes_only` | `bramley: g scrolls to the end on list routes only` |
| `every_binding_has_one_help_row` | `bramley: every binding has a help line with its keys` |
| `question_mark_toggles_help_and_escape_closes_it_first` | `bramley: an open help swallows enter, space and control L and only escape or a question mark closes it` |
| `a_question_mark_typed_into_search_is_text_and_opens_no_help` | `bramley: slash focuses search with an empty query and typed shortcuts change only the text` |
| `an_open_help_swallows_enter_and_keeps_escape_off_the_strip` | `bramley: an open help swallows enter, space and control L and only escape or a question mark closes it` |
| `an_open_help_swallows_space_and_command_l_so_nothing_behind_it_fires` | `bramley: an open help scrolls in a short window and leaves what is behind it alone` |
| `page_down_scrolls_an_open_help_in_a_short_window` | `bramley: an open help scrolls in a short window and leaves what is behind it alone` |

## `ui/library/tests.rs`

| Rust | Blood, or why not |
|---|---|
| `songs_page_in_as_the_list_nears_its_end_and_250_items_give_250_rows` | `core: songs page in as the list nears its end, and 250 items give 250 rows` |
| `only_the_visible_rows_are_built` | `bramley: five thousand songs build only the rows on screen` |
| `the_art_cache_evicts_the_least_recently_used_texture_and_frees_it` | `core: the art cache evicts the least recently used picture and hands back its handle` |
| `covers_on_screen_are_never_evicted_so_135_visible_settle_without_refetching` | `core: covers on screen are never evicted, so 135 visible settle without refetching` |
| `a_failing_cover_is_not_fetched_again_until_its_retry_time` | `core: a failing cover is not asked for again until its retry time` |
| `signing_out_drops_the_art_and_a_cover_landing_afterwards_is_never_uploaded` | `bramley: a cover asked for before signing out never lands after it` |
| `an_error_waits_the_retry_and_a_403_stops_paging_until_signed_out` | `core: an error waits the retry, and a 403 stops paging until signed out` |
| `opening_another_playlist_starts_its_tracks_afresh` | `core: opening another playlist starts its tracks afresh` |
| `opening_a_library_album_reads_its_tracks_from_the_library` | `core: opening a library album reads its tracks from the library` |
| `clicking_a_track_plays_the_playlist_from_that_track` | `core: clicking a track plays the playlist from that track` |
| `an_artist_reads_its_albums_then_each_albums_tracks_in_turn_and_starts_afresh_per_artist` | `core: an artist reads its albums, then each album's tracks in turn, and starts afresh per artist` |
| `artists_are_built_only_where_visible_as_names_without_art` | `bramley: artists are built only where visible, as names without art` |
| `an_artist_opens_its_view_and_its_songs_and_albums_play_in_context` | `core: an artist opens its view, and its songs and albums play in context` |
| `signing_out_clears_the_artists_and_a_403_on_an_artist_asks_for_sign_in` | `core: signing out clears the artists, and a 403 on an artist asks for sign-in` |
| `a_library_403_that_clears_on_retry_is_not_a_sign_out` | `core: a library 403 that clears on retry is not a sign-out` |
| `a_failing_albums_call_is_not_retried_once_the_artist_view_is_left` | `core: a failing albums call is not retried once the artist view is left` |
| `an_unreadable_album_is_skipped_and_counted_while_a_network_error_is_retried` | `core: an unreadable album is skipped and counted, while a network error is retried` |
| `a_drawn_want_asks_for_a_frame_and_each_pending_page_names_its_deadline` | `core: a drawn want asks for a turn, and each pending page names its deadline` |
| `a_rate_limit_waits_its_retry_after_but_never_less_than_the_retry` | `core: a rate limit waits its retry-after but never less than the retry` |
| `rows_built_counts_both_artist_views_in_the_frame` | `core: rows built counts both artist views in one turn` |
| `songs_queue_from_the_click_onwards_and_albums_play_whole` | `core: songs queue from the click onwards and albums play whole` |
| `a_native_queue_swaps_in_the_catalog_id_only_for_a_rows_that_carry_one` | does not apply: macOS only: catalog ids for the system queue |
| `a_native_window_clicked_deep_in_an_a_playlist_still_tops_up_in_list_order` | does not apply: macOS only: catalog ids for the system queue |
| `signed_out_sends_nothing_clears_the_library_and_drops_late_replies` | `core: signed out sends nothing, clears the library and drops late replies` |
| `library_status_and_source_carry_no_names_or_log_calls` | `core: library status and source carry no names or log calls` |
| `a_songs_window_tops_up_16_at_a_time_near_its_end_up_to_a_hard_cap` | `core: a songs window tops up 16 at a time near its end, up to a hard cap` |
| `a_top_up_that_never_lands_is_resent_with_backoff_then_given_up_with_a_notice` | `core: a top-up that never lands is resent with backoff, then given up with a notice` |
| `only_the_queue_the_user_started_from_the_list_is_topped_up` | `core: only the queue the user started from the list is topped up` |
| `a_window_stops_following_a_playlist_that_was_replaced` | `core: a window stops following a playlist that was replaced` |
| `scroll_end_pages_in_the_whole_list_then_lets_go_and_top_and_a_wheel_end_it` | `bramley: scroll end pages in the whole list, rings its last row and lets go, and a wheel lets go too` |
| `a_pinned_scroll_end_repaints_only_while_a_page_can_be_sent` | `core: a pinned scroll to the end pages in the whole list, then lets go` and `core: a failed page while pinned to the end waits its backoff` |
| `the_sidebar_nests_playlists_under_the_playlists_link_after_albums_and_songs` | `bramley: hundreds of playlists stay above the footer, scroll, and open` and `bramley: nav items and player controls carry accessible labels` |
| `the_chevron_folds_and_unfolds_the_playlists_and_the_link_still_opens_the_page` | `bramley: the chevron folds and unfolds the playlists and the link still opens the page` |
| `hundreds_of_playlists_still_leave_albums_songs_and_sign_out_on_screen` | `bramley: hundreds of playlists stay above the footer, scroll, and open` |
| `the_footer_stays_below_the_playlist_rows_and_a_sliver_of_list_is_never_drawn_over_it` | `bramley: hundreds of playlists stay above the footer, scroll, and open` |
| `typing_a_letter_or_a_prefix_jumps_to_the_first_matching_artist` | `core: typing a letter or a prefix jumps to the first matching artist` |
| `typing_ignores_punctuation_and_spaces_in_the_names_it_matches` | `core: typing ignores punctuation, spaces and case in the names it matches` |
| `j_moves_and_a_started_prefix_still_jumps` | `bramley: typing a prefix jumps, a bare j moves, and a started prefix takes every letter` |
| `right_past_the_last_column_enters_the_strip_and_enter_jumps` | `bramley: right past the last column enters the strip, enter jumps, and left or escape leaves it` |
| `left_and_escape_leave_the_strip` | `bramley: right past the last column enters the strip, enter jumps, and left or escape leaves it` |
| `up_down_j_k_walk_the_strip_clamped_enter_jumps_and_a_jump_ends_the_prefix` | `bramley: j, k and the arrows walk the strip clamped at both ends` and `core: a strip jump goes to its letter and ends the prefix` |
| `tab_out_of_the_strip_leaves_it_and_the_ring_does_not_come_back` | `bramley: right past the last column enters the strip, enter jumps, and left or escape leaves it` |
| `the_cursor_lands_on_the_true_last_row_once_a_pinned_scroll_end_has_paged_in` | `bramley: scroll end pages in the whole list, rings its last row and lets go, and a wheel lets go too` |
| `the_index_strip_jumps_to_a_letter` | `bramley: the strip jumps to a letter by click` |
| `typing_is_left_alone_for_space_shortcuts_the_search_box_and_other_lists` | `core: typing is left alone for space and for lists that do not jump` and `bramley: no bound key fires while a text field has focus` and `bramley: typing on albums jumps the grid and typing on songs does nothing` |
| `a_letter_not_loaded_yet_pages_on_until_it_arrives_then_stops_when_the_list_ends` | `core: a letter not loaded yet pages on until it arrives, then stops when the list ends` |
| `a_catalog_artist_lists_its_albums_from_the_catalog_and_an_album_opens_its_view` | `core: a catalog artist lists its albums from the catalog, and an album opens its view` |
| `typing_on_albums_jumps_the_grid_to_the_row_of_the_first_match` | `bramley: typing on albums jumps the grid and typing on songs does nothing` |
| `a_changed_first_page_replaces_the_stale_one_in_place_and_an_old_session_is_ignored` | `core: a changed first page replaces the stale one in place, and an old session's is ignored` |
| `a_403_on_revalidation_reloads_the_list_live_and_the_403_rules_end_in_sign_out` | `core: a 403 on revalidation reloads the list live, and the 403 rules end in sign-out` |
| `warm_asks_for_the_urls_and_sizes_the_library_view_asks_for` | `core: only Apple's art host is asked, and at the pixels the row needs` and `app: warm's art is found under the app's own key without another request` |
| `the_a_to_z_strip_fits_any_height_keeping_a_and_z_and_thinning_to_fewer_letters` | `core: the A to Z strip fits any height, keeping A and Z and thinning to fewer letters` |
| `a_letter_the_thin_strip_hides_still_jumps_through_its_neighbour_and_by_typing` | `core: a letter the thin strip hides still jumps through its neighbour and by typing` |
| `thirty_downs_build_focus_and_announce_row_thirty` | `bramley: enter plays the ringed song and nothing else moves the player` |
| `the_ringed_row_and_its_ring_are_fully_inside_the_view_after_every_move` | `bramley: home, end and page keys move by list and viewport with the whole ring in view` |
| `home_end_and_page_keys_move_by_list_and_viewport` | `bramley: home, end and page keys move by list and viewport with the whole ring in view` |
| `moving_focus_never_emits_an_action` | `bramley: home, end and page keys move by list and viewport with the whole ring in view` |
| `enter_on_albums_plays_the_focused_album_and_a_repeated_enter_plays_nothing` | `bramley: enter on albums plays the ringed album once and a held enter plays nothing` |
| `tab_reaches_the_artist_songs_list_and_down_then_moves_it` | `bramley: an artist page names the artist, counts the albums it could not read and lists albums then songs` |

## `ui/detail/tests.rs`

| Rust | Blood, or why not |
|---|---|
| `queue_places_count_only_what_musickit_keeps_and_totals_wait_for_every_page` | `core: queue places count only what MusicKit keeps, and totals wait for every page` |
| `a_click_plays_its_queue_place_and_past_musickits_first_page_a_window_of_songs` | `core: a click plays its queue place, and past MusicKit's first page a window of songs` |
| `clicking_a_row_play_or_shuffle_sends_that_action` | `bramley: an album page shows its cover, totals, buttons and tracks` |
| `opening_fetches_once_pages_the_rest_and_drops_replies_for_another_album` | `core: opening fetches once, pages the rest and drops replies for another album` |
| `a_silent_or_failed_fetch_ends_in_an_error_not_a_spinner` | `core: a silent or failed fetch ends in an error, not a spinner` |
| `signed_out_nothing_is_fetched_and_an_open_album_drops_its_tracks_and_art` | `core: signed out nothing is fetched, and an open album drops its tracks and art` |
| `a_fresh_album_replaces_the_stale_one_and_only_the_first_fetch_revalidates` | `core: a fresh album replaces the stale one, and only the first fetch revalidates` |
| `a_403_on_revalidating_an_album_reopens_it_live` | `core: a 403 on revalidating an album reopens it live` |
| `a_narrow_header_stacks_the_cover_above_the_title_and_wraps_the_buttons_inside_the_window` | `bramley: a narrow header stacks the cover above the title with its buttons inside the window` |
| `down_arrows_focus_track_rows_and_play_nothing` | `bramley: down arrows ring album tracks and play nothing` |
| `the_cursor_skips_disabled_rows_so_focus_always_lands_on_a_playable_one` | `bramley: the cursor skips tracks that cannot play` |
| `a_second_album_walks_from_its_own_first_row_not_the_first_ones_place` | `bramley: a second album walks from its own first row` |

## `tests.rs`: the loop in app.rs

These run in `socket_tests.blood`, `account_tests.blood` and `pace_tests.blood` against a fake HTTP service, a fake keyring and a fake player.

| Rust test | Here |
|---|---|
| `status_reports_shuffle_and_repeat_from_the_engine_and_off_before_it_starts` | `core: each command is acknowledged with its number, and status follows the player` and `player: shuffle and repeat are off before the engine starts and then follow its snapshots` |
| `cli_round_trip_acks_each_command_with_the_seq_it_was_assigned` | `core: each command is acknowledged with its number, and status follows the player` |
| `the_volume_is_set_from_the_cli_shown_in_status_and_survives_a_relaunch` | `core: a volume set over the socket shows at once and is on disk after an immediate quit` |
| `quitting_right_after_a_volume_change_still_writes_it` | `core: a volume set over the socket shows at once and is on disk after an immediate quit` |
| `mcp_requests_reach_the_app_marked_as_an_agent` | `core: play, search and library commands are answered over the socket` |
| `cli_play_while_signed_out_is_refused_and_spawns_nothing` | `core: play is refused while signed out and starts no player` |
| `a_command_past_its_deadline_is_never_applied_and_reports_an_error` | `mcp: a command past its deadline is never applied and reports an error` |
| `a_request_queued_behind_a_stalled_one_is_never_applied_after_its_client_gave_up` | `desk: a request queued behind a stalled one is never applied after its client gave up` |
| `requests_drained_in_time_are_both_applied` | `desk: requests drained in time are both applied` |
| `clicking_a_home_cover_opens_that_albums_detail` | `bramley: clicking a home cover opens that album` |
| `a_sign_in_needed_snapshot_hides_the_covers_in_the_frame_it_arrives` | `core: a sign-in the player asks for hides the covers in the turn it arrives` and `bramley: signing out hides the covers in the frame it arrives` |
| `a_storefront_403_asks_for_sign_in_and_a_401_blames_the_developer_token` | `core: a refused storefront signs the user out and hides the covers` and `core: a rejected developer token is a banner that still offers sign-in, and fails a search` |
| `a_storefront_403_that_clears_on_retry_leaves_the_user_signed_in` | `core: a refused storefront that clears on retry leaves the user signed in` |
| `status_names_why_the_engine_asked_for_sign_in_or_failed_to_load` | `core: the status says why the player asked for sign-in or failed to load` |
| `a_rejected_developer_token_outranks_sign_in_needed_and_still_offers_sign_in` | `core: a rejected developer token is a banner that still offers sign-in, and fails a search` and `bramley: every banner offers sign in while signed out and none does while signed in` |
| `a_renewed_developer_token_clears_the_rejected_banner_on_either_renewal_path` | `core: a developer token renewed in the config or in the cache clears the banner` |
| `a_playback_error_other_than_sign_in_outranks_the_developer_banner` | `core: a rejected developer token is a banner that still offers sign-in, and fails a search` |
| `sign_in_revalidates_with_the_new_token_and_sign_out_shuts_down_and_forgets` | `core: signing in through the page keeps the token and signs in` and `core: sign-out answers only when the stored sign-in is gone` |
| `play_then_sign_out_in_one_frame_never_reaches_the_engine` | `core: play then sign-out before the next pass leaves nothing playing` |
| `a_token_post_in_flight_across_sign_out_is_refused_and_never_stored` | `app: a token post in flight across a sign-out is refused and never stored` |
| `until_the_startup_keyring_check_answers_play_is_refused_and_no_banner_flashes` | `core: until the startup check answers, play is refused and no banner shows` |
| `the_startup_keyring_check_records_why_it_left_the_user_signed_out` | `core: the startup check records why it left the user signed out` |
| `the_status_file_is_owner_only` | `core: the status file is owner-only and holds no names` |
| `the_status_file_never_holds_the_title_or_artist_but_now_still_answers_with_them` | `core: the status file is owner-only and holds no names` |
| `a_library_403_shows_sign_in_needed_like_the_covers_do` | `core: a refused library page signs the user out` |
| `cli_search_is_handed_to_the_api_worker_and_its_results_relayed` | `core: play, search and library commands are answered over the socket` |
| `cli_open_moves_the_window_like_a_click_and_scroll_is_refused_outside_a_list` | `core: open and scroll work like a click, and scroll is refused outside a list` |
| `the_app_retries_a_failed_home_chart_only_while_home_is_the_route` | `core: a failed home chart is asked for again only while Home shows` |
| `cli_library_playlists_runs_on_the_api_worker_and_relays_the_page` | `core: play, search and library commands are answered over the socket` |
| `a_search_past_its_deadline_is_not_applied_and_leaves_the_next_one_alone` | `core: a command or search that waits past its deadline is never applied` |
| `an_agent_request_raises_the_app_notice_and_only_dismissal_records_it` | `core: an agent's request raises the notice and only dismissing it records that` |
| `a_rejected_developer_token_fails_cli_search` | `core: a rejected developer token is a banner that still offers sign-in, and fails a search` |
| `cli_search_takes_the_user_token_from_the_keyring_and_refuses_without_one` | `core: a search without a stored sign-in is refused` and `app: the client's tokens come from the stores, a missing user token is signed out, and nothing prints them` |
| `no_developer_token_anywhere_is_a_banner_in_the_app` | `core: no developer token anywhere is a banner` |
| `a_cli_search_fills_the_search_view_but_an_agent_search_leaves_the_window_alone` | `core: a search from the command line opens the Search page and an agent's search does not` |
| `engine_counts_reach_their_own_status_keys` | `core: each command is acknowledged with its number, and status follows the player` |
| `sign_out_wipes_the_api_cache_and_keeps_the_art_cache` | `core: sign-out wipes the API cache and keeps the art cache` |
| `sign_out_wipes_the_cached_home_grid` | `core: sign-out wipes the kept Home grid` |
| `an_app_with_nothing_changing_requests_no_repaint_on_any_page` | `core: signed in with nothing changing no page asks for another turn` and `core: signed out, typing or resting never spins the wake schedule` and `bramley: an app with nothing changing asks for no frame on any page and a key wakes it` |
| `a_paused_player_idles_and_a_playing_one_keeps_its_one_second_tick` | `bramley: a paused player idles and a playing one ticks once a second` and `core: a playing song wakes the app each second, less often parked, and never hidden` |
| `a_command_the_engine_never_answers_is_released_by_a_timed_wake` | `core: a command the player never answers is released by a timed wake` |
| `a_hidden_window_asks_for_no_tick_while_playing_yet_its_logic_still_runs` | `core: a playing song wakes the app each second, less often parked, and never hidden` (the core rule; the toolkit never says a window is hidden, see live.sh hide) |
| `every_way_a_window_can_be_visible_or_unknown_keeps_the_playing_tick` | `core: a playing song wakes the app each second, less often parked, and never hidden` |
| `pace_returns_what_is_left_below_the_floor_and_nothing_otherwise` | `bramley: a pass that starts too soon after the last one waits out the floor` |
| `back_to_back_passes_wait_out_the_floor_except_the_first` | `bramley: a pass that starts too soon after the last one waits out the floor` |
| `a_parked_window_asks_only_for_the_slow_wake_while_playing_yet_its_logic_still_runs` | `core: a playing song wakes the app each second, less often parked, and never hidden` |
| `a_window_on_a_display_keeps_the_playing_tick_and_leaving_the_parked_spot_repaints_at_once` | `core: a playing song wakes the app each second, less often parked, and never hidden` |
| `a_window_on_a_display_gets_every_engine_wake_at_once` | `player: a window on a display gets every engine wake at once` |
| `a_parked_window_never_gets_more_than_one_slow_engine_wake_however_often_the_engine_calls` | `player: a parked window never gets more than one slow engine wake however often the engine calls` |
| `a_parked_and_hidden_window_keeps_the_plain_engine_wake` | does not apply: parking needs the list of displays, which Rust leaves empty on Linux, so a window is never parked there |
| `a_parked_paused_player_still_gets_a_slow_wake_for_playback_resumed_elsewhere` | `core: a playing song wakes the app each second, less often parked, and never hidden` |
| `a_status_request_is_answered_from_the_current_snapshot_while_parked` | does not apply: parking needs the list of displays, which Rust leaves empty on Linux, so a window is never parked there |
| `a_window_becoming_visible_again_repaints_at_once` | `core: a playing song wakes the app each second, less often parked, and never hidden` (the core rule; the toolkit never says a window is hidden, see live.sh hide) |
| `a_failed_home_chart_wakes_the_app_for_its_retry_only_while_home_shows` | `core: a failed home chart wakes the app only while Home shows` |
| `a_page_opened_while_idle_is_fetched_without_another_event` | `core: typing and an open album reach the API once signed in` |
| `the_status_file_gets_one_trailing_write_within_a_second_of_the_last_frame_and_then_rests` | `core: the status file gets one trailing write and then rests` |
| `a_failed_page_names_the_end_of_its_backoff_on_every_frame` | `core: a failed page names the end of its wait on every turn` |

Added here: `desktop players see and control what plays, and nothing once signed out` (`media_tests`, on a private bus), and the tests in those files with no Rust name above.

The tests of the other files are in `docs/window-tests.tsv`.
