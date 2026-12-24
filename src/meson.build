libephymain_sources = [
  'bookmarks/ephy-bookmark.vala',
  'bookmarks/ephy-bookmark-properties.vala',
  'bookmarks/ephy-bookmark-row.vala',
  'bookmarks/ephy-bookmark-tag-row.vala',
  'bookmarks/ephy-bookmarks-dialog.vala',
  'bookmarks/ephy-bookmarks-export.vala',
  'bookmarks/ephy-bookmarks-import.vala',
  'bookmarks/ephy-bookmarks-manager.vala',
  'ephy-action-bar.vala',
  'ephy-action-bar-end.vala',
  'ephy-action-bar-start.vala',
  'ephy-action-helper.vala',
  'ephy-certificate-dialog.vala',
  'ephy-desktop-utils.vala',
  'ephy-downloads-paintable.vala',
  'ephy-downloads-popover.vala',
  'ephy-download-widget.vala',
  'ephy-encoding-dialog.vala',
  'ephy-encoding-row.vala',
  'ephy-fullscreen-box.vala',
  'ephy-header-bar.vala',
  'ephy-history-dialog.vala',
  'ephy-history-dialog-row.vala',
  'ephy-link.vala',
  'ephy-location-controller.vala',
  'ephy-location-entry.vala',
  'ephy-lockdown.vala',
  'ephy-mouse-gesture-controller.vala',
  'ephy-navigation-history-menu.vala',
  'ephy-page-menu-button.vala',
  'ephy-passwords-view.vala',
  'ephy-privacy-report.vala',
  'ephy-security-dialog.vala',
  'ephy-session.vala',
  'ephy-shell.vala',
  'ephy-site-menu-button.vala',
  'ephy-suggestion-model.vala',
  'ephy-tab-view.vala',
  'ephy-title-box.vala',
  'ephy-title-widget.vala',
  'ephy-toolbar-utils.vala',
  'ephy-window.vala',
  ask_sources,
  'context-menu-commands.vala',
  'preferences/autofill-view.vala',
  'preferences/clear-data-view.vala',
  'preferences/ephy-data-view.vala',
  'preferences/ephy-lang-row.vala',
  'preferences/ephy-prefs-dialog.vala',
  'preferences/ephy-search-engine-listbox.vala',
  'preferences/ephy-search-engine-row.vala',
  'preferences/prefs-appearance-page.vala',
  'preferences/prefs-features-page.vala',
  'preferences/prefs-general-page.vala',
  'preferences/prefs-privacy-page.vala',
  'preferences/prefs-search-engine-page.vala',
  'preferences/webapp-additional-urls-dialog.vala',
  'window-commands.vala',
  compile_schemas
]

blueprints = custom_target('blueprints',
  input: files(
    'resources/gtk/action-bar.blp',
    'resources/gtk/action-bar-end.blp',
    'resources/gtk/action-bar-start.blp',
    'resources/gtk/autofill-view.blp',
    'resources/gtk/bookmark-properties.blp',
    'resources/gtk/bookmark-row.blp',
    'resources/gtk/bookmark-tag-row.blp',
    'resources/gtk/bookmarks-dialog.blp',
    'resources/gtk/clear-data-view.blp',
    'resources/gtk/data-view.blp',
    'resources/gtk/download-widget.blp',
    'resources/gtk/downloads-popover.blp',
    'resources/gtk/encoding-dialog.blp',
    'resources/gtk/encoding-row.blp',
    'resources/gtk/header-bar.blp',
    'resources/gtk/fullscreen-box.blp',
    'resources/gtk/history-dialog.blp',
    'resources/gtk/history-dialog-row.blp',
    'resources/gtk/lang-row.blp',
    'resources/gtk/location-entry.blp',
    'resources/gtk/page-menu-button.blp',
    'resources/gtk/password-popover.blp',
    'resources/gtk/password-popover-row.blp',
    'resources/gtk/passwords-view.blp',
    'resources/gtk/prefs-appearance-page.blp',
    'resources/gtk/prefs-dialog.blp',
    'resources/gtk/prefs-features-page.blp',
    'resources/gtk/prefs-general-page.blp',
    'resources/gtk/prefs-lang-dialog.blp',
    'resources/gtk/prefs-privacy-page.blp',
    'resources/gtk/prefs-search-engine-page.blp',
    'resources/gtk/privacy-report.blp',
    'resources/gtk/search-engine-listbox.blp',
    'resources/gtk/search-engine-row.blp',
    'resources/gtk/security-dialog.blp',
    'resources/gtk/shortcuts-dialog.blp',
    'resources/gtk/site-menu-button.blp',
    'resources/gtk/tab-view.blp',
    'resources/gtk/title-box.blp',
    'resources/gtk/webapp-additional-urls-dialog.blp',
    'resources/gtk/window.blp',
  ),
  output: '.',
  command: [find_program('blueprint-compiler'), 'batch-compile', '@OUTPUT@', '@CURRENT_SOURCE_DIR@', '@INPUT@'],
)

libephymain_deps = [
  config_h,
  ephyembed_dep,
  ephymisc_dep,
  gcr_dep,
  gdk_pixbuf_dep,
  granite_dep,
  gstreamer_dep,
  gvdb_dep,
  libadwaita_dep,
  libsoup_dep,
  marble_dep,
  portal_dep,
  webkitgtk_dep,
]

libephymain_includes = include_directories(
  '.',
  '..',
  '../oculus',
  '../lib/contrib',
  'bookmarks',
  'preferences',
)

libephymain = shared_library('ephymain',
  libephymain_sources,
  dependencies: libephymain_deps,
  c_args: vala_c_args + ['-DGETTEXT_PACKAGE="oculus-web"', '-DGCR_API_SUBJECT_TO_CHANGE'],  # the Vala code does not include config.h
  vala_args: vala_args + ['--pkg=posix', '--pkg=ephy-embed-c', '--pkg=ephy-bookmarks-c', '--pkg=ephy-gvdb',
                          '--pkg=ephy-dialogs-c', '--pkg=ephy-prefs-c',
                          '--pkg=ephy-commands-c', '--pkg=ephy-toolbar-c', '--pkg=marble-core-1'],  # for the types in the embed and Marble vapis
  vala_header: 'ephy-main-vala.h',
  vala_vapi: 'ephy-main.vapi',
  include_directories: libephymain_includes,
  install: true,
  install_dir: pkglibdir,
  install_rpath: pkglibdir
)

ephymain_dep = declare_dependency(
  link_with: libephymain,
  include_directories: libephymain_includes,
  dependencies: libephymain_deps
)


# The helper programs are Vala
helper_vala_args = vala_args + ['--pkg=ephy-bookmarks-c', '--pkg=ephy-dialogs-c', '--pkg=ephy-prefs-c', '--pkg=ephy-gvdb', '--pkg=posix', '--pkg=marble-core-1', '--pkg=ephy-embed-c', '--pkg=ephy-toolbar-c']

ephy_profile_migrator = executable('ephy-profile-migrator',
  'profile-migrator/ephy-profile-migrator.vala',
  dependencies: ephymain_dep,
  c_args: vala_c_args,
  vala_args: helper_vala_args,
  install: true,
  install_dir: pkglibexecdir,
  install_rpath: pkglibdir
)


executable('oculus-web-search-provider',
  'search-provider/ephy-search-provider.vala',
  'search-provider/ephy-search-provider-main.vala',
  dependencies: ephymain_dep,
  c_args: vala_c_args,
  vala_args: helper_vala_args,
  install: true,
  install_dir: libexecdir,
  install_rpath: pkglibdir
)

executable('oculus-web-webapp-provider',
  'webapp-provider/ephy-webapp-provider.vala',
  'webapp-provider/ephy-webapp-provider-main.vala',
  dependencies: ephymain_dep,
  c_args: vala_c_args,
  vala_args: helper_vala_args,
  install: true,
  install_dir: libexecdir,
  install_rpath: pkglibdir
)

gresource_conf = configuration_data()
gresource_conf.set('appid', application_id)
resource_files = configure_file(
  input: 'resources/oculus-web.gresource.xml.in',
  output: 'oculus-web.gresource.xml',
  configuration: gresource_conf
)
resources = gnome.compile_resources('oculus-web-resources',
    resource_files,
    c_name: 'oculus_web',
    dependencies: [blueprints],
    source_dir: [
      'resources',
      meson.project_source_root() / 'src' / 'resources',
      meson.project_build_root() / 'data'
    ]
)

oculus_web_sources = [
  'ephy-main.vala',
  resources,
  highlightjs_resources,
  readability_resources
]

# Web app launchers written by Oculus Web 51.2 still start the browser by its old name
install_symlink('epiphany', install_dir: get_option('prefix') / get_option('bindir'), pointing_to: 'oculus-web')

oculus_web = executable('oculus-web',
  oculus_web_sources,
  dependencies: ephymain_dep,
  c_args: vala_c_args,
  vala_args: helper_vala_args,
  install: true,
  install_rpath: pkglibdir
)
