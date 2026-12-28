# Oculus Web

The web browser of Oculus Desktop (`com.oculusdesktop.web`): Granite and the Oculus Platform, parental controls,
activity history, and questions about the page you are reading, answered by the model that runs on your computer.

Oculus Web originated as [GNOME Web](https://gitlab.gnome.org/GNOME/epiphany), has been heavily modified and is maintained by Oculus (ADR 0040 in the Oculus `docs`
repository). Changes are not sent to GNOME.

Oculus Web is written in Vala, so upstream changes can't be merged. `scripts/upstream-review.sh` lists the GNOME Web
commits made since the last review; security fixes among them have to be ported by hand. Firefox Sync and web
extensions, which GNOME Web has, are not part of Oculus Web.

## Building

It builds against the Oculus Platform and SDK 27.0, which provide Granite, Marble and WebKitGTK:

```bash
flatpak run org.flatpak.Builder --user --install --force-clean build-flatpak com.oculusdesktop.web.yml
```

A merge to `main` rebuilds it in the Oculus Flatpak remote.

## Data

Your history, bookmarks, passwords and settings stay on your computer. On first start, Oculus Web copies the data of
an earlier version of itself, or of GNOME Web, and leaves the original in place.

## License

GPL-3.0-or-later; see `COPYING`. Copyright of the GNOME Web code stays with its authors.
