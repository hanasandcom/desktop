#include "screen_capture.h"

#include <X11/Xlib.h>
#include <X11/keysym.h>
#include <gdk/gdkx.h>
#if defined(GDK_WINDOWING_WAYLAND)
#include <gdk/gdkwayland.h>
#endif
#include <initializer_list>

namespace {
struct Capture {
  guint references = 1;
  bool closing = false;
  GtkWindow* window;
  FlMethodChannel* channel;
  Display* hotkeys = nullptr;
  KeyCode key = 0;
  GdkMonitor* monitor = nullptr;
  GDBusConnection* portal = nullptr;
  guint portal_shortcut_subscription = 0;
  gchar* portal_session = nullptr;
  guint portal_token = 0;
  bool overlay = false;
  bool decorated = true;
  bool maximized = false;
  int x = 0, y = 0, width = 0, height = 0;
};

Capture* capture_ref(Capture* capture) {
  ++capture->references;
  return capture;
}

void capture_unref(Capture* capture) {
  if (--capture->references != 0) return;
  g_clear_object(&capture->portal);
  g_clear_pointer(&capture->portal_session, g_free);
  g_clear_object(&capture->monitor);
  g_clear_object(&capture->channel);
  delete capture;
}

constexpr char kPortalName[] = "org.freedesktop.portal.Desktop";
constexpr char kPortalPath[] = "/org/freedesktop/portal/desktop";
constexpr char kScreenshotInterface[] = "org.freedesktop.portal.Screenshot";
constexpr char kRequestInterface[] = "org.freedesktop.portal.Request";
constexpr char kShortcutsInterface[] = "org.freedesktop.portal.GlobalShortcuts";

gchar* request_path(GDBusConnection* bus, const char* token) {
  const gchar* unique = g_dbus_connection_get_unique_name(bus);
  g_autofree gchar* sender = g_strdup(unique && unique[0] == ':'
                                          ? unique + 1
                                          : (unique ? unique : ""));
  for (gchar* p = sender; *p; ++p) {
    if (*p == '.') *p = '_';
  }
  return g_strdup_printf("/org/freedesktop/portal/desktop/request/%s/%s",
                         sender, token);
}

gchar* next_token(Capture* capture, const char* prefix) {
  return g_strdup_printf("hanasand_%s_%u", prefix, ++capture->portal_token);
}

void fail_call(FlMethodCall* call, const char* code, const char* message) {
  fl_method_call_respond_error(call, code, message, nullptr, nullptr);
  g_object_unref(call);
}

void finish_portal_screenshot(FlMethodCall* call, const gchar* uri) {
  g_autoptr(GFile) file = g_file_new_for_uri(uri);
  gchar* contents = nullptr;
  gsize length = 0;
  g_autoptr(GError) error = nullptr;
  if (!g_file_load_contents(file, nullptr, &contents, &length, nullptr, &error)) {
    fail_call(call, "capture_failed", "The screenshot portal did not return an image.");
    return;
  }
  g_autoptr(GdkPixbufLoader) loader = gdk_pixbuf_loader_new();
  if (!loader || !gdk_pixbuf_loader_write(loader,
          reinterpret_cast<const guchar*>(contents), length, nullptr) ||
      !gdk_pixbuf_loader_close(loader, nullptr)) {
    g_free(contents);
    fail_call(call, "capture_failed", "The screenshot portal returned an unreadable image.");
    return;
  }
  g_free(contents);
  GdkPixbuf* image = gdk_pixbuf_loader_get_pixbuf(loader);
  gchar* buffer = nullptr;
  gsize png_length = 0;
  if (!image || !gdk_pixbuf_save_to_buffer(image, &buffer, &png_length,
                                           "png", nullptr, nullptr)) {
    fail_call(call, "capture_failed", "Could not encode the captured display.");
    return;
  }
  g_autoptr(FlValue) value = fl_value_new_uint8_list(
      reinterpret_cast<const uint8_t*>(buffer), png_length);
  g_free(buffer);
  fl_method_call_respond_success(call, value, nullptr);
  g_object_unref(call);
}

struct PortalResponse {
  Capture* capture;
  FlMethodCall* call;
  gchar* request;
  guint subscription;
};

void portal_screenshot_response(GDBusConnection*, const gchar*, const gchar*,
                                const gchar*, const gchar*, GVariant* params,
                                gpointer data) {
  auto* response = static_cast<PortalResponse*>(data);
  guint code = 2;
  g_autoptr(GVariant) results = nullptr;
  g_variant_get(params, "(u@a{sv})", &code, &results);
  g_dbus_connection_signal_unsubscribe(response->capture->portal,
                                        response->subscription);
  if (code != 0) {
    fail_call(response->call, code == 1 ? "capture_cancelled" : "capture_failed",
              code == 1 ? "Screen capture was cancelled." :
                          "The desktop screenshot portal could not capture the display.");
  } else {
    const gchar* uri = nullptr;
    if (g_variant_lookup(results, "uri", "&s", &uri) && uri) {
      finish_portal_screenshot(response->call, uri);
    } else {
      fail_call(response->call, "capture_failed",
                "The desktop screenshot portal returned no image location.");
    }
  }
  g_free(response->request);
  capture_unref(response->capture);
  delete response;
}

void capture_screen_wayland(Capture* capture, FlMethodCall* call) {
  g_autoptr(GError) error = nullptr;
  if (!capture->portal)
    capture->portal = g_bus_get_sync(G_BUS_TYPE_SESSION, nullptr, &error);
  if (!capture->portal) {
    fail_call(FL_METHOD_CALL(g_object_ref(call)), "capture_failed",
              "The desktop screenshot portal is unavailable.");
    return;
  }
  GdkDisplay* display = gtk_widget_get_display(GTK_WIDGET(capture->window));
  GdkDevice* pointer = gdk_seat_get_pointer(gdk_display_get_default_seat(display));
  if (pointer) {
    gint x = 0, y = 0;
    gdk_device_get_position(pointer, nullptr, &x, &y);
    GdkMonitor* monitor = gdk_display_get_monitor_at_point(display, x, y);
    if (monitor) g_set_object(&capture->monitor, monitor);
  }
  g_autofree gchar* token = next_token(capture, "shot");
  g_autofree gchar* path = request_path(capture->portal, token);
  auto* response = new PortalResponse{capture_ref(capture),
                                      FL_METHOD_CALL(g_object_ref(call)),
                                      g_strdup(path), 0};
  response->subscription = g_dbus_connection_signal_subscribe(
      capture->portal, kPortalName, kRequestInterface, "Response", path,
      nullptr, G_DBUS_SIGNAL_FLAGS_NONE, portal_screenshot_response,
      response, nullptr);
  GVariantBuilder options;
  g_variant_builder_init(&options, G_VARIANT_TYPE_VARDICT);
  g_variant_builder_add(&options, "{sv}", "handle_token",
                        g_variant_new_string(token));
  g_variant_builder_add(&options, "{sv}", "interactive",
                        g_variant_new_boolean(FALSE));
  g_variant_builder_add(&options, "{sv}", "target",
                        g_variant_new_uint32(1));
  g_autoptr(GVariant) result = g_dbus_connection_call_sync(
      capture->portal, kPortalName, kPortalPath, kScreenshotInterface,
      "Screenshot", g_variant_new("(s@a{sv})", "", g_variant_builder_end(&options)),
      G_VARIANT_TYPE("(o)"), G_DBUS_CALL_FLAGS_NONE, 5000, nullptr, &error);
  if (!result) {
    g_dbus_connection_signal_unsubscribe(capture->portal, response->subscription);
    fail_call(response->call, "capture_failed", "The desktop screenshot portal is unavailable.");
    g_free(response->request);
    capture_unref(response->capture);
    delete response;
    return;
  }
  const gchar* actual_path = nullptr;
  g_variant_get(result, "(&o)", &actual_path);
  if (g_strcmp0(actual_path, response->request) != 0) {
    g_dbus_connection_signal_unsubscribe(capture->portal, response->subscription);
    g_free(response->request);
    response->request = g_strdup(actual_path);
    response->subscription = g_dbus_connection_signal_subscribe(
        capture->portal, kPortalName, kRequestInterface, "Response", actual_path,
        nullptr, G_DBUS_SIGNAL_FLAGS_NONE, portal_screenshot_response,
        response, nullptr);
  }
}

enum class ShortcutRequestKind { kCreateSession, kBindShortcuts };
struct ShortcutRequest {
  Capture* capture;
  ShortcutRequestKind kind;
  gchar* request;
  guint subscription;
};

void portal_shortcut_activated(GDBusConnection*, const gchar*, const gchar*,
                               const gchar*, const gchar*, GVariant* params,
                               gpointer data) {
  auto* capture = static_cast<Capture*>(data);
  const gchar* session = nullptr;
  const gchar* shortcut = nullptr;
  guint64 timestamp = 0;
  g_autoptr(GVariant) options = nullptr;
  g_variant_get(params, "(&o&st@a{sv})", &session, &shortcut,
                &timestamp, &options);
  (void)timestamp;
  (void)options;
  if (g_strcmp0(session, capture->portal_session) == 0 &&
      g_str_equal(shortcut, "hanasand-screenshot")) {
    fl_method_channel_invoke_method(capture->channel,
                                    "globalCaptureRequested", nullptr,
                                    nullptr, nullptr, nullptr);
  }
}

void bind_wayland_shortcut(Capture* capture);

void portal_shortcut_response(GDBusConnection*, const gchar*, const gchar*,
                              const gchar*, const gchar*, GVariant* params,
                              gpointer data) {
  auto* request = static_cast<ShortcutRequest*>(data);
  guint code = 2;
  g_autoptr(GVariant) results = nullptr;
  g_variant_get(params, "(u@a{sv})", &code, &results);
  g_dbus_connection_signal_unsubscribe(request->capture->portal,
                                        request->subscription);
  if (!request->capture->closing && code == 0 &&
      request->kind == ShortcutRequestKind::kCreateSession) {
    const gchar* session = nullptr;
    // The portal spec mistakenly exposes this one result as a string, so keep
    // the documented wire type for compatibility.
    if (g_variant_lookup(results, "session_handle", "&s", &session) && session) {
      g_free(request->capture->portal_session);
      request->capture->portal_session = g_strdup(session);
      bind_wayland_shortcut(request->capture);
    }
  } else if (!request->capture->closing && code == 0 &&
             request->kind == ShortcutRequestKind::kBindShortcuts) {
    g_autoptr(GVariant) shortcuts = g_variant_lookup_value(
        results, "shortcuts", G_VARIANT_TYPE("a(sa{sv})"));
    bool bound = false;
    if (shortcuts) {
      GVariantIter iter;
      const gchar* shortcut = nullptr;
      g_autoptr(GVariant) properties = nullptr;
      g_variant_iter_init(&iter, shortcuts);
      while (g_variant_iter_next(&iter, "(&s@a{sv})", &shortcut, &properties)) {
        if (g_str_equal(shortcut, "hanasand-screenshot")) bound = true;
        g_clear_pointer(&properties, g_variant_unref);
      }
    }
    if (bound) {
      request->capture->portal_shortcut_subscription =
          g_dbus_connection_signal_subscribe(
              request->capture->portal, kPortalName, kShortcutsInterface,
              "Activated", kPortalPath, nullptr, G_DBUS_SIGNAL_FLAGS_NONE,
              portal_shortcut_activated, request->capture, nullptr);
    } else {
      g_warning("The desktop portal did not bind the screenshot shortcut");
    }
  } else {
    g_warning("Wayland screenshot shortcut was not enabled by the desktop portal");
  }
  g_free(request->request);
  capture_unref(request->capture);
  delete request;
}

ShortcutRequest* subscribe_shortcut_request(Capture* capture, const gchar* path,
                                             ShortcutRequestKind kind) {
  auto* request = new ShortcutRequest{capture_ref(capture), kind,
                                      g_strdup(path), 0};
  request->subscription = g_dbus_connection_signal_subscribe(
      capture->portal, kPortalName, kRequestInterface, "Response", path,
      nullptr, G_DBUS_SIGNAL_FLAGS_NONE, portal_shortcut_response,
      request, nullptr);
  return request;
}

void bind_wayland_shortcut(Capture* capture) {
  g_autofree gchar* token = next_token(capture, "bind");
  g_autofree gchar* path = request_path(capture->portal, token);
  auto* request = subscribe_shortcut_request(
      capture, path, ShortcutRequestKind::kBindShortcuts);
  GVariantBuilder shortcut_properties;
  g_variant_builder_init(&shortcut_properties, G_VARIANT_TYPE_VARDICT);
  g_variant_builder_add(&shortcut_properties, "{sv}", "description",
                        g_variant_new_string("Capture screenshot"));
  g_variant_builder_add(&shortcut_properties, "{sv}", "preferred_trigger",
                        g_variant_new_string("CTRL+SHIFT+S"));
  GVariantBuilder shortcuts;
  g_variant_builder_init(&shortcuts, G_VARIANT_TYPE("a(sa{sv})"));
  g_variant_builder_add(&shortcuts, "(s@a{sv})", "hanasand-screenshot",
                        g_variant_builder_end(&shortcut_properties));
  GVariantBuilder options;
  g_variant_builder_init(&options, G_VARIANT_TYPE_VARDICT);
  g_variant_builder_add(&options, "{sv}", "handle_token",
                        g_variant_new_string(token));
  g_autoptr(GError) error = nullptr;
  g_autoptr(GVariant) result = g_dbus_connection_call_sync(
      capture->portal, kPortalName, kPortalPath, kShortcutsInterface,
      "BindShortcuts",
      g_variant_new("(o@a(sa{sv})s@a{sv})", capture->portal_session,
                    g_variant_builder_end(&shortcuts), "",
                    g_variant_builder_end(&options)),
      G_VARIANT_TYPE("(o)"), G_DBUS_CALL_FLAGS_NONE, 5000, nullptr, &error);
  if (!result) {
    g_dbus_connection_signal_unsubscribe(capture->portal, request->subscription);
    g_free(request->request);
    capture_unref(request->capture);
    delete request;
    g_warning("Could not register the Wayland screenshot shortcut: %s",
              error ? error->message : "unknown portal error");
    return;
  }
  const gchar* actual_path = nullptr;
  g_variant_get(result, "(&o)", &actual_path);
  if (g_strcmp0(actual_path, path) != 0) {
    g_dbus_connection_signal_unsubscribe(capture->portal, request->subscription);
    g_free(request->request);
    request->request = g_strdup(actual_path);
    request->subscription = g_dbus_connection_signal_subscribe(
        capture->portal, kPortalName, kRequestInterface, "Response", actual_path,
        nullptr, G_DBUS_SIGNAL_FLAGS_NONE, portal_shortcut_response,
        request, nullptr);
  }
}

void create_wayland_shortcut_session(Capture* capture) {
  g_autoptr(GError) error = nullptr;
  if (!capture->portal)
    capture->portal = g_bus_get_sync(G_BUS_TYPE_SESSION, nullptr, &error);
  if (!capture->portal) {
    g_warning("The Wayland global-shortcuts portal is unavailable");
    return;
  }
  g_autofree gchar* token = next_token(capture, "session");
  g_autofree gchar* path = request_path(capture->portal, token);
  auto* request = subscribe_shortcut_request(
      capture, path, ShortcutRequestKind::kCreateSession);
  GVariantBuilder options;
  g_variant_builder_init(&options, G_VARIANT_TYPE_VARDICT);
  g_variant_builder_add(&options, "{sv}", "handle_token",
                        g_variant_new_string(token));
  g_autofree gchar* session_token = next_token(capture, "shortcuts");
  g_variant_builder_add(&options, "{sv}", "session_handle_token",
                        g_variant_new_string(session_token));
  g_autoptr(GVariant) result = g_dbus_connection_call_sync(
      capture->portal, kPortalName, kPortalPath, kShortcutsInterface,
      "CreateSession", g_variant_new("(@a{sv})", g_variant_builder_end(&options)),
      G_VARIANT_TYPE("(o)"), G_DBUS_CALL_FLAGS_NONE, 5000, nullptr, &error);
  if (!result) {
    g_dbus_connection_signal_unsubscribe(capture->portal, request->subscription);
    g_free(request->request);
    capture_unref(request->capture);
    delete request;
    g_warning("Could not create the Wayland screenshot shortcut session: %s",
              error ? error->message : "unknown portal error");
    return;
  }
  const gchar* actual_path = nullptr;
  g_variant_get(result, "(&o)", &actual_path);
  if (g_strcmp0(actual_path, path) != 0) {
    g_dbus_connection_signal_unsubscribe(capture->portal, request->subscription);
    g_free(request->request);
    request->request = g_strdup(actual_path);
    request->subscription = g_dbus_connection_signal_subscribe(
        capture->portal, kPortalName, kRequestInterface, "Response", actual_path,
        nullptr, G_DBUS_SIGNAL_FLAGS_NONE, portal_shortcut_response,
        request, nullptr);
  }
}

bool is_wayland_display(GdkDisplay* display) {
#if defined(GDK_WINDOWING_WAYLAND)
  return GDK_IS_WAYLAND_DISPLAY(display);
#else
  return false;
#endif
}

void reply(FlMethodCall* call, bool success) {
  g_autoptr(FlValue) value = fl_value_new_bool(success);
  fl_method_call_respond_success(call, value, nullptr);
}

void capture_screen(Capture* capture, FlMethodCall* call) {
  GdkDisplay* display = gtk_widget_get_display(GTK_WIDGET(capture->window));
  if (!GDK_IS_X11_DISPLAY(display)) {
    if (is_wayland_display(display)) {
      capture_screen_wayland(capture, call);
      return;
    }
    fl_method_call_respond_error(call, "capture_unsupported",
        "Screen capture is unavailable on this display backend.", nullptr, nullptr);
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
  capture->closing = true;
  if (capture->key) {
    gdk_window_remove_filter(nullptr, read_hotkey, capture);
    for (unsigned int lock : kLocks) {
      XUngrabKey(capture->hotkeys, capture->key, ControlMask | ShiftMask | lock,
                 DefaultRootWindow(capture->hotkeys));
    }
  }
  if (capture->portal_shortcut_subscription && capture->portal)
    g_dbus_connection_signal_unsubscribe(capture->portal,
                                          capture->portal_shortcut_subscription);
  if (capture->portal_session && capture->portal) {
    g_dbus_connection_call(capture->portal, kPortalName,
        capture->portal_session, "org.freedesktop.portal.Session", "Close",
        nullptr, nullptr, G_DBUS_CALL_FLAGS_NONE, 1000, nullptr, nullptr, nullptr);
  }
  fl_method_channel_set_method_call_handler(capture->channel, nullptr, nullptr, nullptr);
  capture_unref(capture);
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
  if (is_wayland_display(display)) {
    create_wayland_shortcut_session(capture);
    return;
  }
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
