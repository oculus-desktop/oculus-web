libephymisc_sources = [
  'contrib/dzl-fuzzy-mutable-index.vala',
  'contrib/dzl-suggestion.vala',
  'contrib/gnome-languages.vala',
  'ephy-adaptive-mode.vala',
  'ephy-debug.vala',
  'ephy-favicon-helpers.vala',
  'ephy-file-dialog-utils.vala',
  'ephy-file-helpers.vala',
  'ephy-flatpak-utils.vala',
  'ephy-json-utils.vala',
  'ephy-langs.vala',
  'ephy-lib-defines.vala',
  'ephy-opensearch-autodiscovery-link.vala',
  'ephy-opensearch-engine.vala',
  'ephy-output-encoding.vala',
  'ephy-permissions-manager.vala',
  'ephy-pixbuf-utils.vala',
  'ephy-prefs.vala',
  'ephy-profile-utils.vala',
  'ephy-search-engine.vala',
  'ephy-search-engine-manager.vala',
  'ephy-secret-queue.vala',
  'ephy-secret-utils.vala',
  'ephy-security-levels.vala',
  'ephy-settings.vala',
  'ephy-signal-accumulator.vala',
  'ephy-smaps.vala',
  'ephy-snapshot-service.vala',
  'ephy-sqlite-connection.vala',
  'ephy-sqlite-statement.vala',
  'ephy-string.vala',
  'ephy-suggestion.vala',
  'ephy-time-helpers.vala',
  'ephy-uri-helpers.vala',
  'ephy-user-agent.vala',
  'ephy-web-app-utils.vala',
  'ephy-zoom.vala',
  'history/ephy-history-service.vala',
  'history/ephy-history-service-hosts-table.vala',
  'history/ephy-history-service-urls-table.vala',
  'history/ephy-history-service-visits-table.vala',
  'history/ephy-history-types.vala',
  'passwords/ephy-password-export.vala',
  'passwords/ephy-password-import.vala',
  'passwords/ephy-password-manager.vala',
  'passwords/ephy-password-record.vala'
]

libephymisc_deps = [
  config_h,
  cairo_dep,
  gdk_pixbuf_dep,
  gio_dep,
  gio_unix_dep,
  glib_dep,
  gsettings_desktop_schemas,
  gtk_dep,
  json_glib_dep,
  libadwaita_dep,
  libsecret_dep,
  libsoup_dep,
  libxml_dep,
  m_dep,
  nettle_dep,
  portal_dep,
  sqlite3_dep,
  webkitgtk_dep
]

libephymisc_includes = include_directories(
  '.',
  '..',
  'contrib',
  'history',
  'passwords',
)

libephymisc = shared_library('ephymisc',
  libephymisc_sources,
  dependencies: libephymisc_deps,
  include_directories: libephymisc_includes,
  c_args: vala_c_args,
  vala_args: vala_args + ['--pkg=posix', '--pkg=ephy-history-c', '--pkg=ephy-passwords-c'],
  vala_header: 'ephy-lib-vala.h',
  vala_vapi: 'ephy-lib.vapi',
  install: true,
  install_dir: pkglibdir,
  install_rpath: pkglibdir
)

ephymisc_dep = declare_dependency(
  link_with: libephymisc,
  include_directories: libephymisc_includes,
  dependencies: libephymisc_deps
)

subdir('autofill')
