po_dir = join_paths(meson.project_source_root(), 'po')

icondir = join_paths('icons', 'hicolor', 'scalable', 'apps')
install_data(
  join_paths(icondir, ('@0@.svg').format(application_id)),
  install_dir: join_paths(datadir, icondir),
)

icondir = join_paths('icons', 'hicolor', 'symbolic', 'apps')
install_data(
  join_paths(icondir, 'com.oculusdesktop.web-symbolic.svg'),
  install_dir: join_paths(datadir, icondir),
  rename: '@0@-symbolic.svg'.format(application_id)
)

desktop_conf = configuration_data()
desktop_conf.set('icon', application_id)
desktop = i18n.merge_file(
  input: configure_file(
    input: files('com.oculusdesktop.web.desktop.in.in'),
    output: 'com.oculusdesktop.web.desktop.in',
    configuration: desktop_conf
  ),
  output: '@0@.desktop'.format(application_id),
  install: true,
  install_dir: desktopdir,
  po_dir: po_dir,
  type: 'desktop'
)

metainfo_conf = configuration_data()
metainfo_conf.set('appid', application_id)
metainfo = i18n.merge_file(
  input: configure_file(
    input: files('com.oculusdesktop.web.metainfo.xml.in.in'),
    output: 'com.oculusdesktop.web.metainfo.xml.in',
    configuration: metainfo_conf
  ),
  output: '@0@.metainfo.xml'.format(application_id),
  install: true,
  install_dir: join_paths(datadir, 'metainfo'),
  po_dir: po_dir
)

# glib-compile-schemas needs the enums and the schema in one directory, and the build one so that tests run without
# the browser being installed. Developer mode also looks for schemas there.
#
# https://github.com/mesonbuild/meson/issues/1687
install_data('com.oculusdesktop.web.enums.xml',
  install_dir: join_paths(datadir, 'glib-2.0', 'schemas')
)
copy_enums = custom_target('copy-enums-to-builddir',
  input: 'com.oculusdesktop.web.enums.xml',
  output: '@PLAINNAME@',
  command: ['cp', '@INPUT@', '@OUTPUT@']
)
copy_gschema = custom_target('copy-gschema-to-builddir',
  input: 'com.oculusdesktop.web.gschema.xml',
  output: 'renamed-hack.gschema.xml',
  command: ['cp', '@INPUT@', '@OUTPUT@']
)
compile_schemas = custom_target('glib-compile-schemas',
  output: 'gschemas.compiled',
  install: false,
  command: [find_program('glib-compile-schemas'),
    meson.current_build_dir()
  ],
  depends: [copy_enums, copy_gschema]
)
install_data('com.oculusdesktop.web.gschema.xml',
  install_dir: join_paths(datadir, 'glib-2.0', 'schemas')
)

service_conf = configuration_data()
service_conf.set('appid', application_id)
service_conf.set('libexecdir', libexecdir)
configure_file(
  input: 'com.oculusdesktop.web.SearchProvider.service.in',
  output: '@0@.SearchProvider.service'.format(application_id),
  configuration: service_conf,
  install_dir: servicedir
)

configure_file(
  input: 'com.oculusdesktop.web.WebAppProvider.service.in',
  output: 'com.oculusdesktop.web.WebAppProvider.service',
  configuration: service_conf,
  install_dir: servicedir
)

search_provider_conf = configuration_data()
search_provider_conf.set('appid', application_id)
search_provider_conf.set('profile', profile != '' ? '/' + profile : '')
configure_file(
  configuration: search_provider_conf,
  input: files('com.oculusdesktop.web.SearchProvider.ini.in'),
  install_dir: join_paths(datadir, 'gnome-shell', 'search-providers'),
  output: '@0@.SearchProvider.ini'.format(application_id)
)

desktop_file_validate = find_program('desktop-file-validate', required: false)
if desktop_file_validate.found()
  test(
    'validate-desktop',
    desktop_file_validate,
    args: desktop.full_path(),
    depends: desktop
  )
endif

appstreamcli = find_program('appstreamcli', required: false)
if appstreamcli.found()
  test(
    'validate-metainfo', appstreamcli,
    args: [
      'validate', '--no-net', metainfo.full_path()
    ],
    depends: metainfo
  )
endif
