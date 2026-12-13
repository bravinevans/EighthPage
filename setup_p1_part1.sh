#!/usr/bin/env bash
set -euo pipefail

rm -rf packages

echo "==> 1. Initializing Flutter desktop project (io.github.bravinevans.draftline)..."
flutter create \
  --org io.github.bravinevans \
  --project-name draftline \
  --platforms=linux,macos,windows \
  .

echo "==> 2. Installing dependencies..."
flutter pub add path_provider path file_picker pdf cryptography xml

echo "==> 3. Creating directory layout & fetching Courier Prime fonts..."
mkdir -p \
  lib/theme lib/models lib/parser lib/pagination lib/export \
  lib/storage lib/licensing lib/screens lib/widgets \
  assets/fonts assets/icons packaging/arch test

FONT_BASE="https://raw.githubusercontent.com/google/fonts/main/ofl/courierprime"
for font in \
  CourierPrime-Regular.ttf \
  CourierPrime-Bold.ttf \
  CourierPrime-Italic.ttf \
  CourierPrime-BoldItalic.ttf; do
  curl -fsSL "${FONT_BASE}/${font}" -o "assets/fonts/${font}"
done

echo "==> 4. Configuring pubspec.yaml assets & fonts..."
python3 - << 'PY'
with open("pubspec.yaml", "r", encoding="utf-8") as f:
    text = f.read()

marker = "\nflutter:\n"
idx = text.find(marker)
if idx != -1:
    text = text[:idx]

text += """
flutter:
  uses-material-design: false
  assets:
    - assets/icons/draftline.svg
    - assets/icons/draftline.png
  fonts:
    - family: CourierPrime
      fonts:
        - asset: assets/fonts/CourierPrime-Regular.ttf
        - asset: assets/fonts/CourierPrime-Bold.ttf
          weight: 700
        - asset: assets/fonts/CourierPrime-Italic.ttf
          style: italic
        - asset: assets/fonts/CourierPrime-BoldItalic.ttf
          weight: 700
          style: italic
"""
with open("pubspec.yaml", "w", encoding="utf-8") as f:
    f.write(text)
PY
flutter pub get

echo "==> 5. Generating DraftLine monochrome geometric script/nib icon..."
cat << 'SVG' > assets/icons/draftline.svg
<svg xmlns="http://www.w3.org/2000/svg" width="256" height="256" viewBox="0 0 256 256" fill="none">
  <rect x="8" y="8" width="240" height="240" rx="44" fill="#18181B" stroke="#27272A" stroke-width="4"/>
  <path d="M128 46L178 136L154 186H102L78 136L128 46Z" stroke="#FAFAFA" stroke-width="10" stroke-linejoin="miter"/>
  <line x1="128" y1="46" x2="128" y2="122" stroke="#FAFAFA" stroke-width="8"/>
  <circle cx="128" cy="130" r="8" fill="#FAFAFA"/>
  <line x1="76" y1="206" x2="180" y2="206" stroke="#FAFAFA" stroke-width="10" stroke-linecap="square"/>
</svg>
SVG

python3 - << 'PY'
import math, struct, zlib

W, H = 256, 256
def blend(dst, src):
    sr, sg, sb, sa = src
    if sa <= 0: return dst
    dr, dg, db, da = dst
    a = sa / 255.0
    inv = 1.0 - a
    return (int(sr*a + dr*inv), int(sg*a + dg*inv), int(sb*a + db*inv), min(255, int(sa + da*inv)))

def dist_seg(px, py, x1, y1, x2, y2):
    vx, vy = x2 - x1, y2 - y1
    wx, wy = px - x1, py - y1
    c1 = vx * wx + vy * wy
    if c1 <= 0: return math.hypot(px - x1, py - y1)
    c2 = vx * vx + vy * vy
    if c2 <= c1: return math.hypot(px - x2, py - y2)
    b = c1 / c2
    return math.hypot(px - (x1 + b * vx), py - (y1 + b * vy))

def rrect_sdf(px, py, x0, y0, x1, y1, r):
    cx, cy = (x0 + x1) * 0.5, (y0 + y1) * 0.5
    hx, hy = (x1 - x0) * 0.5 - r, (y1 - y0) * 0.5 - r
    dx, dy = abs(px - cx) - hx, abs(py - cy) - hy
    return math.hypot(max(dx, 0.0), max(dy, 0.0)) + min(max(dx, dy), 0.0) - r

segs = [
    (128.0, 46.0, 178.0, 136.0, 5.0),
    (178.0, 136.0, 154.0, 186.0, 5.0),
    (154.0, 186.0, 102.0, 186.0, 5.0),
    (102.0, 186.0, 78.0, 136.0, 5.0),
    (78.0, 136.0, 128.0, 46.0, 5.0),
    (128.0, 46.0, 128.0, 122.0, 4.0),
    (76.0, 206.0, 180.0, 206.0, 5.0),
]

rows = []
for y in range(H):
    row = bytearray()
    for x in range(W):
        px, py = x + 0.5, y + 0.5
        col = (0, 0, 0, 0)
        d_out = rrect_sdf(px, py, 8.0, 8.0, 248.0, 248.0, 44.0)
        if d_out < 1.0:
            a = max(0.0, min(1.0, 0.5 - d_out))
            col = blend(col, (0x18, 0x18, 0x1B, int(a * 255)))
            ba = max(0.0, min(1.0, 2.0 - abs(d_out + 2.0)))
            col = blend(col, (0x27, 0x27, 0x2A, int(ba * a * 255)))
        ms = min(dist_seg(px, py, *s[:4]) - s[4] for s in segs)
        dfg = min(ms, math.hypot(px - 128.0, py - 130.0) - 8.0)
        if dfg < 1.0:
            fa = max(0.0, min(1.0, 0.5 - dfg))
            col = blend(col, (0xFA, 0xFA, 0xFA, int(fa * 255)))
        row.extend(col)
    rows.append(b"\x00" + bytes(row))

raw = b"".join(rows)
def chunk(tag, data):
    return struct.pack("!I", len(data)) + tag + data + struct.pack("!I", zlib.crc32(tag + data) & 0xFFFFFFFF)

png = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack("!IIBBBBB", W, H, 8, 6, 0, 0, 0)) + chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b"")
with open("assets/icons/draftline.png", "wb") as f:
    f.write(png)
PY

echo "==> 6. Configuring Linux CMakeLists.txt, my_application.cc, and Arch packaging..."
sed -i 's/set(BINARY_NAME ".*")/set(BINARY_NAME "draftline")/' linux/CMakeLists.txt
sed -i 's/set(APPLICATION_ID ".*")/set(APPLICATION_ID "io.github.bravinevans.draftline")/' linux/CMakeLists.txt

cat << 'CC' > linux/runner/my_application.cc
#include "my_application.h"

#include <flutter_linux/flutter_linux.h>
#ifdef GDK_WINDOWING_X11
#include <gdk/gdkx.h>
#endif

#include "flutter/generated_plugin_registrant.h"

struct _MyApplication {
  GtkApplication parent_instance;
  char** dart_entrypoint_arguments;
};

G_DEFINE_TYPE(MyApplication, my_application, GTK_TYPE_APPLICATION)

static void my_application_activate(GApplication* application) {
  MyApplication* self = MY_APPLICATION(application);
  GtkWindow* window =
      GTK_WINDOW(gtk_application_window_new(GTK_APPLICATION(application)));

  gboolean use_header_bar = TRUE;
#ifdef GDK_WINDOWING_X11
  GdkScreen* screen = gtk_window_get_screen(window);
  if (GDK_IS_X11_SCREEN(screen)) {
    const gchar* wm_name = gdk_x11_screen_get_window_manager_name(screen);
    if (g_strcmp0(wm_name, "GNOME Shell") != 0) {
      use_header_bar = FALSE;
    }
  }
#endif
  if (use_header_bar) {
    GtkHeaderBar* header_bar = GTK_HEADER_BAR(gtk_header_bar_new());
    gtk_widget_show(GTK_WIDGET(header_bar));
    gtk_header_bar_set_title(header_bar, "DraftLine");
    gtk_header_bar_set_show_close_button(header_bar, TRUE);
    gtk_window_set_titlebar(window, GTK_WIDGET(header_bar));
  } else {
    gtk_window_set_title(window, "DraftLine");
  }

  gtk_window_set_default_size(window, 1360, 860);

  g_autofree gchar* exe_path = g_file_read_link("/proc/self/exe", nullptr);
  if (exe_path != nullptr) {
    g_autofree gchar* bin_dir = g_path_get_dirname(exe_path);
    g_autofree gchar* icon_path = g_build_filename(
        bin_dir, "data", "flutter_assets", "assets", "icons", "draftline.png", nullptr);
    if (g_file_test(icon_path, G_FILE_TEST_EXISTS)) {
      gtk_window_set_icon_from_file(window, icon_path, nullptr);
    } else {
      gtk_window_set_icon_name(window, APPLICATION_ID);
    }
  } else {
    gtk_window_set_icon_name(window, APPLICATION_ID);
  }

  g_autoptr(FlDartProject) project = fl_dart_project_new();
  fl_dart_project_set_dart_entrypoint_arguments(
      project, self->dart_entrypoint_arguments);

  FlView* view = fl_view_new(project);
  GdkRGBA background_color;
  gdk_rgba_parse(&background_color, "#09090B");
  fl_view_set_background_color(view, &background_color);
  gtk_widget_show(GTK_WIDGET(view));
  gtk_container_add(GTK_CONTAINER(window), GTK_WIDGET(view));

  fl_register_plugins(FL_PLUGIN_REGISTRY(view));

  gtk_widget_show(GTK_WIDGET(window));
  gtk_widget_grab_focus(GTK_WIDGET(view));
}

static gboolean my_application_local_command_line(GApplication* application,
                                                  gchar*** arguments,
                                                  int* exit_status) {
  MyApplication* self = MY_APPLICATION(application);
  self->dart_entrypoint_arguments = g_strdupv(*arguments + 1);

  g_autoptr(GError) error = nullptr;
  if (!g_application_register(application, nullptr, &error)) {
    g_warning("Failed to register: %s", error->message);
    *exit_status = 1;
    return TRUE;
  }

  g_application_activate(application);
  *exit_status = 0;

  return TRUE;
}

static void my_application_startup(GApplication* application) {
  G_APPLICATION_CLASS(my_application_parent_class)->startup(application);
}

static void my_application_shutdown(GApplication* application) {
  G_APPLICATION_CLASS(my_application_parent_class)->shutdown(application);
}

static void my_application_dispose(GObject* object) {
  MyApplication* self = MY_APPLICATION(object);
  g_clear_pointer(&self->dart_entrypoint_arguments, g_strfreev);
  G_OBJECT_CLASS(my_application_parent_class)->dispose(object);
}

static void my_application_class_init(MyApplicationClass* klass) {
  G_APPLICATION_CLASS(klass)->activate = my_application_activate;
  G_APPLICATION_CLASS(klass)->local_command_line =
      my_application_local_command_line;
  G_APPLICATION_CLASS(klass)->startup = my_application_startup;
  G_APPLICATION_CLASS(klass)->shutdown = my_application_shutdown;
  G_OBJECT_CLASS(klass)->dispose = my_application_dispose;
}

static void my_application_init(MyApplication* self) {}

MyApplication* my_application_new() {
  g_set_prgname(APPLICATION_ID);
  return MY_APPLICATION(g_object_new(my_application_get_type(),
                                     "application-id", APPLICATION_ID,
                                     "flags", G_APPLICATION_NON_UNIQUE,
                                     nullptr));
}
CC

cat << 'DESKTOP' > packaging/arch/draftline.desktop
[Desktop Entry]
Type=Application
Version=1.0
Name=DraftLine
GenericName=Screenwriting Studio
Comment=Offline-first native screenwriting studio with strict WGA typography
Exec=draftline %F
Icon=io.github.bravinevans.draftline
Terminal=false
Categories=Office;WordProcessor;AudioVideo;
MimeType=text/x-fountain;application/x-final-draft;text/plain;
StartupWMClass=io.github.bravinevans.draftline
Keywords=screenplay;screenwriting;fountain;script;wga;
DESKTOP

cat << 'PKGBUILD' > packaging/arch/PKGBUILD
# Maintainer: bravinevans <https://github.com/bravinevans/DraftLine-Desktop>
pkgname=draftline-desktop
pkgver=0.1.0
pkgrel=1
pkgdesc="Native offline-first screenwriting studio modeled on strict WGA typography"
arch=('x86_64' 'aarch64')
url="https://github.com/bravinevans/DraftLine-Desktop"
license=('custom:Proprietary')
depends=('gtk3' 'glib2' 'xz')
makedepends=('flutter' 'cmake' 'ninja' 'clang' 'pkgconf')
source=("git+https://github.com/bravinevans/DraftLine-Desktop.git#tag=v${pkgver}")
sha256sums=('SKIP')

build() {
  cd "${srcdir}/DraftLine-Desktop"
  flutter pub get
  flutter build linux --release
}

package() {
  cd "${srcdir}/DraftLine-Desktop"
  local bundle_dir="build/linux/x64/release/bundle"
  if [[ "${CARCH}" == "aarch64" ]]; then
    bundle_dir="build/linux/arm64/release/bundle"
  fi

  install -dm755 "${pkgdir}/usr/lib/${pkgname}"
  cp -r "${bundle_dir}/"* "${pkgdir}/usr/lib/${pkgname}/"

  install -dm755 "${pkgdir}/usr/bin"
  ln -s "/usr/lib/${pkgname}/draftline" "${pkgdir}/usr/bin/draftline"

  install -Dm644 "packaging/arch/draftline.desktop" \
    "${pkgdir}/usr/share/applications/io.github.bravinevans.draftline.desktop"

  install -Dm644 "assets/icons/draftline.svg" \
    "${pkgdir}/usr/share/icons/hicolor/scalable/apps/io.github.bravinevans.draftline.svg"

  install -Dm644 "assets/icons/draftline.png" \
    "${pkgdir}/usr/share/icons/hicolor/256x256/apps/io.github.bravinevans.draftline.png"
}
PKGBUILD

echo "==> Part 1 complete."
