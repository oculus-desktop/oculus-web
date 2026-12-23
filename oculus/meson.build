# Oculus: the browser's own icon at every size, and elementary's symbolic status icons that Epiphany's elementary
# stylesheet and patches use. Both came from elementary/browser, which the old Oculus Web Flatpak installed.
foreach size : ['16', '24', '32', '48', '64', '128']
  foreach scale : ['', '@2']
    install_data(
      'icons' / size + '.svg',
      install_dir: datadir / 'icons' / 'hicolor' / size + 'x' + size + scale / 'apps',
      rename: application_id + '.svg'
    )
  endforeach
endforeach

foreach icon : run_command('sh', '-c', 'cd "$1" && ls status', 'sh', meson.current_source_dir(), check: true).stdout().split()
  install_data('status' / icon, install_dir: datadir / 'icons' / 'elementary' / 'status' / 'symbolic')
endforeach

# The first-start migration from GNOME Web (ADR 0040). Vala, as our own code is. Started by src/ephy-main.c.
add_languages('vala', required: true)
migrate = executable('oculus-web-migrate',
  'migrate.vala',
  dependencies: [dependency('glib-2.0'), dependency('gio-2.0')],
  install: true,
  install_dir: pkglibexecdir
)

test('oculus-web-migrate', find_program('migrate-test.sh'), args: [migrate])
