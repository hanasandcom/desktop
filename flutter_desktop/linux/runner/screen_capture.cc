#include "screen_capture.h"

#include <X11/Xlib.h>
#include <X11/keysym.h>
#include <gdk/gdkx.h>
#include <initializer_list>

namespace {
struct Capture {
  GtkWindow* window;
  FlMethodChannel* channel;
  Display* hotkeys = nullptr;
  KeyCode key = 0;
  GdkMonitor* monitor = nullptr;
  bool overlay = false;
  bool decorated = true;
  bool maximized = false;
  int x = 0, y = 0, width = 0, height = 0;
};

void reply(FlMethodCall* call, bool success) {
  g_autoptr(FlValue) value = fl_value_new_bool(success);
  fl_method_call_respond_success(call, value, nullptr);
}

void capture_screen(Capture* capture, FlMethodCall* call) {
  GdkDisplay* display = gtk_widget_get_display(GTK_WIDGET(capture->window));
  if (!GDK_IS_X11_DISPLAY(display)) {
    fl_method_call_respond_error(call, "capture_unsupported",
        "Screen capture currently requires an X11 session on Linux.", nullptr, nullptr);
    return;
  }
  GdkDevice* pointer = gdk_seat_get_pointer(gdk_display_get_default_seat(display));
  if (!pointer) {
    fl_method_call_respond_error(call, "capture_failed", "No pointer is available.", nullptr, nullptr);
    return;
  }
  int x, y;
  gdk_device_get_position(pointer, nullptr, &x, &y);
  GdkMonitor* monitor = gdk_display_get_monitor_at_point(display, x, y);
  if (!monitor) {
    fl_method_call_respond_error(call, "capture_failed", "No display is available.", nullptr, nullptr);
    return;
  }
  GdkRectangle rect;
  gdk_monitor_get_geometry(monitor, &rect);
  g_autoptr(GdkPixbuf) image = gdk_pixbuf_get_from_window(
      gdk_get_default_root_window(), rect.x, rect.y, rect.width, rect.height);
  gchar* buffer = nullptr;
  gsize length = 0;
  if (!image || !gdk_pixbuf_save_to_buffer(image, &buffer, &length, "png", nullptr, nullptr)) {
    fl_method_call_respond_error(call, "capture_failed", "Could not capture this display.", nullptr, nullptr);
    return;
  }
  g_set_object(&capture->monitor, monitor);
  g_autoptr(FlValue) value = fl_value_new_uint8_list(
      reinterpret_cast<const uint8_t*>(buffer), length);
  g_free(buffer);
  fl_method_call_respond_success(call, value, nullptr);
}

GdkPixbuf* decode_image(FlValue* value) {
  if (!value || fl_value_get_type(value) != FL_VALUE_TYPE_UINT8_LIST ||
      fl_value_get_length(value) > 160000000) return nullptr;
  g_autoptr(GdkPixbufLoader) loader = gdk_pixbuf_loader_new_with_type("png", nullptr);
  if (!loader || !gdk_pixbuf_loader_write(loader, fl_value_get_uint8_list(value),
                                          fl_value_get_length(value), nullptr) ||
      !gdk_pixbuf_loader_close(loader, nullptr)) return nullptr;
  GdkPixbuf* image = gdk_pixbuf_loader_get_pixbuf(loader);
  return image ? GDK_PIXBUF(g_object_ref(image)) : nullptr;
}

void handle_capture(FlMethodChannel*, FlMethodCall* call, gpointer data) {
  auto* capture = static_cast<Capture*>(data);
  const gchar* method = fl_method_call_get_name(call);
  GtkWindow* window = capture->window;
  if (g_str_equal(method, "captureScreen")) {
    capture_screen(capture, call);
  } else if (g_str_equal(method, "copyPng")) {
    g_autoptr(GdkPixbuf) image = decode_image(fl_method_call_get_args(call));
    if (image) {
      GtkClipboard* clipboard = gtk_clipboard_get(GDK_SELECTION_CLIPBOARD);
      gtk_clipboard_set_image(clipboard, image);
      gtk_clipboard_store(clipboard);
    }
    reply(call, image != nullptr);
  } else if (g_str_equal(method, "printPng")) {
    g_autoptr(GdkPixbuf) image = decode_image(fl_method_call_get_args(call));
    if (!image) {
      reply(call, false);
      return;
    }
    g_autoptr(GtkPrintOperation) operation = gtk_print_operation_new();
    gtk_print_operation_set_n_pages(operation, 1);
    g_signal_connect(operation, "draw-page", G_CALLBACK(+[](
        GtkPrintOperation*, GtkPrintContext* context, gint, gpointer data) {
      auto* pixbuf = GDK_PIXBUF(data);
      cairo_t* canvas = gtk_print_context_get_cairo_context(context);
      const double width = gdk_pixbuf_get_width(pixbuf);
      const double height = gdk_pixbuf_get_height(pixbuf);
      const double scale = MIN(gtk_print_context_get_width(context) / width,
                               gtk_print_context_get_height(context) / height);
      cairo_save(canvas);
      cairo_scale(canvas, scale, scale);
      gdk_cairo_set_source_pixbuf(canvas, pixbuf, 0, 0);
      cairo_paint(canvas);
      cairo_restore(canvas);
    }), image);
    const auto result = gtk_print_operation_run(
        operation, GTK_PRINT_OPERATION_ACTION_PRINT_DIALOG, window, nullptr);
    reply(call, result != GTK_PRINT_OPERATION_RESULT_ERROR);
  } else if (g_str_equal(method, "enterCaptureOverlay")) {
    if (capture->overlay || !capture->monitor) {
      reply(call, false);
      return;
    }
    GdkDisplay* display = gtk_widget_get_display(GTK_WIDGET(window));
    const int n = gdk_display_get_n_monitors(display);
    for (int i = 0; i < n; ++i) {
      if (gdk_display_get_monitor(display, i) != capture->monitor) continue;
      capture->overlay = true;
      gtk_window_get_position(window, &capture->x, &capture->y);
      gtk_window_get_size(window, &capture->width, &capture->height);
      capture->decorated = gtk_window_get_decorated(window);
      capture->maximized = gtk_window_is_maximized(window);
      gtk_window_set_decorated(window, false);
      gtk_window_fullscreen_on_monitor(window, gtk_window_get_screen(window), i);
      gtk_window_present(window);
      break;
    }
    reply(call, capture->overlay);
  } else if (g_str_equal(method, "exitCaptureOverlay")) {
    if (capture->overlay) {
      capture->overlay = false;
      gtk_window_unfullscreen(window);
      gtk_window_set_decorated(window, capture->decorated);
      gtk_window_move(window, capture->x, capture->y);
      gtk_window_resize(window, capture->width, capture->height);
      if (capture->maximized) gtk_window_maximize(window);
    }
    reply(call, true);
  } else {
    fl_method_call_respond_not_implemented(call, nullptr);
  }
}

GdkFilterReturn read_hotkey(GdkXEvent* event, GdkEvent*, gpointer data) {
  auto* capture = static_cast<Capture*>(data);
  auto* key = static_cast<XEvent*>(event);
  if (key->type != KeyPress || key->xkey.keycode != capture->key ||
      (key->xkey.state & (ControlMask | ShiftMask)) != (ControlMask | ShiftMask)) {
    return GDK_FILTER_CONTINUE;
  }
  fl_method_channel_invoke_method(capture->channel, "globalCaptureRequested",
                                  nullptr, nullptr, nullptr, nullptr);
  return GDK_FILTER_REMOVE;
}

constexpr unsigned int kLocks[] = {0, LockMask, Mod2Mask, LockMask | Mod2Mask};

void delete_capture(gpointer data) {
  auto* capture = static_cast<Capture*>(data);
  if (capture->key) {
    gdk_window_remove_filter(nullptr, read_hotkey, capture);
    for (unsigned int lock : kLocks) {
      XUngrabKey(capture->hotkeys, capture->key, ControlMask | ShiftMask | lock,
                 DefaultRootWindow(capture->hotkeys));
    }
  }
  g_clear_object(&capture->monitor);
  fl_method_channel_set_method_call_handler(capture->channel, nullptr, nullptr, nullptr);
  g_object_unref(capture->channel);
  delete capture;
}
}  // namespace

void register_screen_capture(GtkWindow* window, FlView* view) {
  auto* capture = new Capture{};
  capture->window = window;
  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  capture->channel = fl_method_channel_new(
      fl_engine_get_binary_messenger(fl_view_get_engine(view)),
      "com.hanasand.desktop/capture", FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(capture->channel, handle_capture, capture, nullptr);
  g_object_set_data_full(G_OBJECT(window), "screen-capture", capture, delete_capture);

  GdkDisplay* display = gtk_widget_get_display(GTK_WIDGET(window));
  if (!GDK_IS_X11_DISPLAY(display)) return;
  capture->hotkeys = gdk_x11_display_get_xdisplay(display);
  capture->key = XKeysymToKeycode(capture->hotkeys, XK_s);
  if (!capture->key) return;

  // A competing shortcut leaves the in-app action available.
  gdk_x11_display_error_trap_push(display);
  for (unsigned int lock : kLocks) {
    XGrabKey(capture->hotkeys, capture->key, ControlMask | ShiftMask | lock,
             DefaultRootWindow(capture->hotkeys), False, GrabModeAsync, GrabModeAsync);
  }
  gdk_x11_display_error_trap_pop_ignored(display);
  gdk_window_add_filter(nullptr, read_hotkey, capture);
}
