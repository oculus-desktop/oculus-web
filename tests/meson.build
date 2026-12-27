envs = [
  'G_TEST_SRCDIR=' + meson.current_source_dir(),
  'G_TEST_BUILDDIR=' + meson.current_build_dir(),
  'GSETTINGS_SCHEMA_DIR=' + join_paths(meson.project_build_root(), 'data'),
  'GSETTINGS_BACKEND=memory',
  'GTK_IM_MODULE=none',
  'PATH=' + join_paths(meson.project_build_root(), 'src') + ':' + run_command('printenv', 'PATH', check: true).stdout().strip(),
]

test_cargs = vala_c_args + ['-UG_DISABLE_ASSERT', '-I' + meson.current_source_dir()]
if get_option('b_coverage')
  test_cargs += '-DEPHY_TEST_COVERAGE'
endif
# ephy-test-c.vapi binds the few C library calls the tests need
test_vala_args = helper_vala_args + ['--vapidir=' + meson.current_source_dir(), '--pkg=ephy-test-c', '--pkg=posix']

if get_option('unit_tests').enabled()
  # FIXME: https://bugzilla.gnome.org/show_bug.cgi?id=778153
  # download_test = executable('test-ephy-download',
  #   'ephy-download-test.vala',
  #   dependencies: ephymain_dep,
  #   c_args: test_cargs,
  #   vala_args: test_vala_args,
  # )
  # test('Download test',
  #      download_test,
  #      env: envs
  # )

  bookmarks_test = executable('test-ephy-bookmarks',
    'ephy-bookmarks-test.vala',
    'ephy-test-fixtures.vala',
    resources,
    dependencies: ephymain_dep,
    c_args: test_cargs,
    vala_args: test_vala_args,
  )
  test('Bookmarks test',
       bookmarks_test,
       env: envs
  )

  embed_shell_test = executable('test-ephy-embed-shell',
    'ephy-embed-shell-test.vala',
    'ephy-test-fixtures.vala',
    dependencies: ephymain_dep,
    c_args: test_cargs,
    vala_args: test_vala_args,
  )
  test('Embed shell test',
       embed_shell_test,
       env: envs
  )

  embed_utils_test = executable('test-ephy-embed-utils',
    'ephy-embed-utils-test.vala',
    dependencies: ephymain_dep,
    c_args: test_cargs,
    vala_args: test_vala_args,
  )
  test('Embed utils test',
       embed_utils_test,
       env: envs
  )

  encodings_test = executable('test-ephy-encodings',
    'ephy-encodings-test.vala',
    dependencies: ephymain_dep,
    c_args: test_cargs,
    vala_args: test_vala_args,
  )
  test('Encodings test',
       encodings_test,
       env: envs
  )

  file_helpers_test = executable('test-ephy-file-helpers',
    'ephy-file-helpers-test.vala',
    'ephy-test-fixtures.vala',
    dependencies: ephymain_dep,
    c_args: test_cargs,
    vala_args: test_vala_args,
  )
  test('File helpers test',
       file_helpers_test,
       env: envs
  )

  history_test = executable('test-ephy-history',
    'ephy-history-test.vala',
    'ephy-test-fixtures.vala',
    dependencies: ephymain_dep,
    c_args: test_cargs,
    vala_args: test_vala_args,
  )
  test('History test',
       history_test,
       env: envs
  )

  location_entry_test = executable('test-location-entry',
    'ephy-location-entry-test.vala',
    'ephy-test-fixtures.vala',
    resources,
    dependencies: ephymain_dep,
    c_args: test_cargs,
    vala_args: test_vala_args,
  )
  test('Location entry test',
       location_entry_test,
       env: envs
  )

  migration_test = executable('test-ephy-migration',
    'ephy-migration-test.vala',
    'ephy-test-fixtures.vala',
    dependencies: ephymain_dep,
    c_args: test_cargs,
    vala_args: test_vala_args,
  )
  test('Migration test',
    migration_test,
    env: envs,
    depends: ephy_profile_migrator
  )

  search_engine_manager_test = executable('test-ephy-search-engine-manager',
    'ephy-search-engine-manager-test.vala',
    'ephy-test-fixtures.vala',
    dependencies: ephymisc_dep,
    c_args: test_cargs,
    vala_args: vala_args + ['--pkg=posix'],
  )
  test('Search engine manager test',
    search_engine_manager_test,
    env: envs,
  )

  # FIXME: https://bugzilla.gnome.org/show_bug.cgi?id=707220
  # session_test = executable('test-ephy-session',
  #   'ephy-session-test.vala',
  #   'ephy-test-utils.vala',
  #   dependencies: ephymain_dep,
  #   c_args: test_cargs,
  #   vala_args: test_vala_args,
  # )
  # test('Session test',
  #      session_test,
  #      env: envs
  # )

  shell_test = executable('test-ephy-shell',
    'ephy-shell-test.vala',
    'ephy-test-fixtures.vala',
    'ephy-test-utils.vala',
    resources,
    readability_resources,
    dependencies: ephymain_dep,
    c_args: test_cargs,
    vala_args: test_vala_args,
  )
  test('Shell test',
       shell_test,
       env: envs
  )

  shell_pantheon_test = executable('test-ephy-shell-pantheon',
    'ephy-shell-pantheon-test.vala',
    'ephy-test-fixtures.vala',
    'ephy-test-utils.vala',
    resources,
    readability_resources,
    dependencies: ephymain_dep,
    c_args: test_cargs,
    vala_args: test_vala_args,
  )
  test('Shell Pantheon test',
       shell_pantheon_test,
       env: envs
  )

  snapshot_service_test = executable('test-ephy-snapshot-service',
    'ephy-snapshot-service-test.vala',
    'ephy-test-fixtures.vala',
    'ephy-test-utils.vala',
    dependencies: ephymain_dep,
    c_args: test_cargs,
    vala_args: test_vala_args,
  )
  test('Snapshot service test',
       snapshot_service_test,
       env: envs
  )

  sqlite_test = executable('test-ephy-sqlite',
    'ephy-sqlite-test.vala',
    'ephy-test-fixtures.vala',
    dependencies: ephymain_dep,
    c_args: test_cargs,
    vala_args: test_vala_args,
  )
  test('SQLite test',
       sqlite_test,
       env: envs
  )

  output_encoding_test = executable('test-ephy-output-encoding',
    'ephy-output-encoding-test.vala',
    dependencies: ephymain_dep,
    c_args: test_cargs,
    vala_args: test_vala_args,
  )
  test('Output encoding test',
       output_encoding_test,
       env: envs
  )

  string_test = executable('test-ephy-string',
    'ephy-string-test.vala',
    dependencies: ephymain_dep,
    c_args: test_cargs,
    vala_args: test_vala_args,
  )
  test('String test',
       string_test,
       env: envs
  )

  uri_helpers_test = executable('test-ephy-uri-helpers',
    'ephy-uri-helpers-test.vala',
    dependencies: ephymain_dep,
    c_args: test_cargs,
    vala_args: test_vala_args,
  )
  test('URI helpers test',
    uri_helpers_test,
    env: envs
  )

  web_app_utils_test = executable('test-ephy-web-app-utils',
    'ephy-web-app-utils-test.vala',
    dependencies: ephymain_dep,
    c_args: test_cargs,
    vala_args: test_vala_args,
  )
  test('Web app utils test',
       web_app_utils_test,
       env: envs
  )

  web_view_test = executable('test-ephy-web-view',
    'ephy-web-view-test.vala',
    'ephy-test-fixtures.vala',
    resources,
    readability_resources,
    dependencies: ephymain_dep,
    c_args: test_cargs,
    vala_args: test_vala_args,
  )
  test('Web view test',
       web_view_test,
       env: envs
  )

  # Oculus: the Ask pane (oculus/ask.vala), with a stand-in for the model service
  ask_test = executable('test-oculus-ask',
    'oculus-ask-test.vala',
    'ephy-test-fixtures.vala',
    dependencies: ephymain_dep,
    c_args: test_cargs,
    vala_args: test_vala_args,
  )
  test('Ask pane test',
       ask_test,
       env: envs
  )

  ask_window_test = executable('test-oculus-ask-window',
    'oculus-ask-window-test.vala',
    'ephy-test-fixtures.vala',
    resources,
    readability_resources,
    dependencies: ephymain_dep,
    c_args: test_cargs,
    vala_args: test_vala_args,
  )
  test('Ask window test',
       ask_window_test,
       env: envs
  )
  test('Ask private window test',
       ask_window_test,
       args: ['private'],
       env: envs
  )

  autofill_test = executable('test-ephy-autofill',
    'ephy-autofill-test.vala',
    'ephy-test-fixtures.vala',
    dependencies: [gtk_dep, webkitgtk_dep],
    c_args: test_cargs,
  )
  test('Autofill test',
       autofill_test,
       env: envs
  )

  password_test = executable('test-ephy-password',
    'ephy-password-test.vala',
    dependencies: ephymain_dep,
    c_args: test_cargs,
    vala_args: test_vala_args,
  )
  test('Password test',
       password_test,
       env: envs
  )

  password_manager_test = executable('test-ephy-password-manager',
    'ephy-password-manager-test.vala',
    'ephy-test-fixtures.vala',
    dependencies: ephymain_dep,
    c_args: test_cargs,
    vala_args: test_vala_args,
  )
  test('Password manager test',
       password_manager_test,
       env: envs
  )

  clear_data_test = executable('test-ephy-clear-data',
    'ephy-clear-data-test.vala',
    'ephy-test-fixtures.vala',
    resources,
    readability_resources,
    dependencies: ephymain_dep,
    c_args: test_cargs,
    vala_args: test_vala_args,
  )
  test('Clear data test',
       clear_data_test,
       env: envs,
       timeout: 120
  )

  password_roundtrip_test = executable('test-ephy-password-roundtrip',
    'ephy-password-roundtrip-test.vala',
    'ephy-test-fixtures.vala',
    resources,
    readability_resources,
    dependencies: ephymain_dep,
    c_args: test_cargs,
    vala_args: test_vala_args,
  )
  test('Password round trip test',
       password_roundtrip_test,
       env: envs,
       timeout: 120
  )

  private_data_test = executable('test-ephy-private-data',
    'ephy-private-data-test.vala',
    'ephy-test-fixtures.vala',
    resources,
    dependencies: ephymain_dep,
    c_args: test_cargs,
    vala_args: test_vala_args,
  )
  test('Private data test',
       private_data_test,
       env: envs
  )

  web_process_extension_test = executable('test-ephy-web-process-extension',
    'ephy-web-process-extension-test.vala',
    'ephy-test-fixtures.vala',
    dependencies: [gtk_dep, libsoup_dep, webkitgtk_dep],
    c_args: test_cargs,
    vala_args: ['--target-glib=2.84'],
  )
  test('Web process extension test',
       web_process_extension_test,
       env: envs
  )

  # Password sync, with stand-ins for Mauborgne and the keyring's sync service on a private bus
  mauborgne_sync_test = executable('test-ephy-mauborgne-sync',
    'ephy-mauborgne-sync-test.vala',
    'ephy-fake-sync-services.vala',
    'ephy-test-fixtures.vala',
    dependencies: ephymain_dep,
    c_args: test_cargs,
    vala_args: test_vala_args,
  )
  test('Mauborgne sync test',
       mauborgne_sync_test,
       env: envs,
       timeout: 120
  )

  password_sync_test = executable('test-ephy-password-sync',
    'ephy-password-sync-test.vala',
    'ephy-fake-sync-services.vala',
    'ephy-ui-harness.vala',
    'ephy-test-fixtures.vala',
    resources,
    readability_resources,
    dependencies: ephymain_dep,
    c_args: test_cargs,
    vala_args: test_vala_args,
  )
  test('Password sync test',
       password_sync_test,
       env: envs,
       timeout: 120
  )
  test('Password sync private window test',
       password_sync_test,
       args: ['private'],
       env: envs
  )

  # Passkeys, with a stand-in for the portal on a private bus
  passkeys_test = executable('test-ephy-passkeys',
    'ephy-passkeys-test.vala',
    resources,
    dependencies: ephymain_dep,
    c_args: test_cargs,
    vala_args: test_vala_args,
  )
  test('Passkeys test',
       passkeys_test,
       env: envs
  )
  if find_program('node', required: false).found()
    test('Passkeys page script test',
         find_program('passkeys-js-test.sh'),
         args: meson.project_source_root()
    )
  endif

  # Windows and dialogs, driven through their widgets
  foreach name, title : {'prefs': 'Preferences test', 'dialogs': 'Dialogs test',
                         'window-actions': 'Window actions test'}
    test(title,
         executable('test-ephy-' + name,
           'ephy-' + name + '-test.vala',
           'ephy-ui-harness.vala',
           'ephy-test-fixtures.vala',
           resources,
           readability_resources,
           dependencies: ephymain_dep,
           c_args: test_cargs,
           vala_args: test_vala_args,
           build_by_default: false,
         ),
         env: envs,
         timeout: 120
    )
  endforeach
endif
