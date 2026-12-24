libephyautofill_sources = [
  'ephy-autofill-field.vala',
  'ephy-autofill-storage.vala'
]

libephyautofill_deps = [
  config_h,
  ephymisc_dep,
  gio_dep,
  glib_dep,
  gtk_dep,
  libsecret_dep,
  libsoup_dep
]

libephyautofill_includes = include_directories(
  '.',
  '..',
  '../..'
)

libephyautofill = shared_library('ephyautofill',
  libephyautofill_sources,
  dependencies: libephyautofill_deps,
  include_directories: libephyautofill_includes,
  c_args: vala_c_args,
  vala_args: vala_args + ['--pkg=posix'],
  vala_header: 'ephy-autofill-vala.h',
  vala_vapi: 'ephy-autofill.vapi',
  install: true,
  install_dir: pkglibdir,
  install_rpath: pkglibdir
)

ephyautofill_dep = declare_dependency(
  link_with: libephyautofill,
  dependencies: libephyautofill_deps,
  include_directories: libephyautofill_includes
)
