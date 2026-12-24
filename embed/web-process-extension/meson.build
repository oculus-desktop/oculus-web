#
# Web Process Extensions
#

web_process_extension_resource_files = files('resources/oculus-web-process-extension.gresource.xml')
web_process_extension_resources = gnome.compile_resources('oculus-web-process-extension-resources',
    web_process_extension_resource_files,
    c_name: 'oculus_web_process_extension',
    source_dir: 'resources'
)

web_process_extension_sources = [
  'ephy-web-process-extension.vala',
  'ephy-web-process-extension-main.vala',
  'ephy-web-overview-model.vala',
  web_process_extension_resources
]

# Not ephymisc_dep and friends: those bring in webkitgtk-6.0, whose bindings clash with the web process
# extension's. So link the libraries and name what their vapis refer to.
web_process_extension_deps = [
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
  nettle_dep,
  portal_dep,
  sqlite3_dep,
  webkitgtk_web_extension_dep
]

shared_module('ephywebprocessextension',
  web_process_extension_sources,
  dependencies: web_process_extension_deps,
  include_directories: [libephymisc_includes, libephyautofill_includes],
  link_with: [libephymisc, libephyautofill],
  c_args: vala_c_args,
  vala_args: vala_args + ['--pkg=posix'],
  install: true,
  install_dir: webprocessextensionsdir,
  install_rpath: pkglibdir
)
