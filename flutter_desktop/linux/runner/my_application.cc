#include "my_application.h"
#include "screen_capture.h"

#include <flutter_linux/flutter_linux.h>

#include "flutter/generated_plugin_registrant.h"

struct _MyApplication {
  GtkApplication parent_instance;
  char** dart_entrypoint_arguments;
};

G_DEFINE_TYPE(MyApplication, my_application, GTK_TYPE_APPLICATION)

// Called when first Flutter frame received.
static void first_frame_cb(MyApplication* self, FlView* view) {
  gtk_widget_show(gtk_widget_get_toplevel(GTK_WIDGET(view)));
}

// Store logical size only. The compositor owns placement on Wayland.
static constexpr char kSizeKey[] = "normal-size";

static gchar* geometry_file() {
  return g_build_filename(g_get_user_config_dir(), APPLICATION_ID, "window.ini",
                          nullptr);
}

static gboolean remember_size(GtkWidget* widget, GdkEventConfigure*, gpointer) {
  GdkWindow* window = gtk_widget_get_window(widget);
  if (!window || (gdk_window_get_state(window) &
      (GDK_WINDOW_STATE_MAXIMIZED | GDK_WINDOW_STATE_FULLSCREEN |
       GDK_WINDOW_STATE_ICONIFIED))) return FALSE;
  auto* size = static_cast<GdkRectangle*>(
      g_object_get_data(G_OBJECT(widget), kSizeKey));
  gtk_window_get_size(GTK_WINDOW(widget), &size->width, &size->height);
  return FALSE;
}

static gboolean save_size(GtkWidget* widget, GdkEvent*, gpointer) {
  auto* size = static_cast<GdkRectangle*>(
      g_object_get_data(G_OBJECT(widget), kSizeKey));
  g_autofree gchar* path = geometry_file();
  g_autofree gchar* dir = g_path_get_dirname(path);
  if (g_mkdir_with_parents(dir, 0700) == 0) {
    g_autoptr(GKeyFile) file = g_key_file_new();
    g_key_file_set_integer(file, "Window", "width", size->width);
    g_key_file_set_integer(file, "Window", "height", size->height);
    g_key_file_save_to_file(file, path, nullptr);
  }
  return FALSE;
}

static void restore_size(GtkWindow* window) {
  g_autoptr(GKeyFile) file = g_key_file_new();
  g_autofree gchar* path = geometry_file();
  auto* size = g_new0(GdkRectangle, 1);
  size->width = 1280;
  size->height = 720;
  if (g_key_file_load_from_file(file, path, G_KEY_FILE_NONE, nullptr)) {
    int width = g_key_file_get_integer(file, "Window", "width", nullptr);
    int height = g_key_file_get_integer(file, "Window", "height", nullptr);
    if (width >= 320 && width <= 32768 && height >= 240 && height <= 32768) {
      size->width = width;
      size->height = height;
    }
  }
  GdkDisplay* display = gtk_widget_get_display(GTK_WIDGET(window));
  GdkMonitor* monitor = gdk_display_get_primary_monitor(display);
  if (!monitor && gdk_display_get_n_monitors(display) > 0)
    monitor = gdk_display_get_monitor(display, 0);
  if (monitor) {
    GdkRectangle work;
    gdk_monitor_get_workarea(monitor, &work);
    size->width = MIN(size->width, work.width);
    size->height = MIN(size->height, work.height);
  }
  gtk_window_set_default_size(window, size->width, size->height);
  g_object_set_data_full(G_OBJECT(window), kSizeKey, size, g_free);
  g_signal_connect(window, "configure-event", G_CALLBACK(remember_size), nullptr);
  g_signal_connect(window, "delete-event", G_CALLBACK(save_size), nullptr);
}

// Implements GApplication::activate.
static void my_application_activate(GApplication* application) {
  MyApplication* self = MY_APPLICATION(application);

  GList* windows = gtk_application_get_windows(GTK_APPLICATION(application));
  if (windows) {
    gtk_window_present(GTK_WINDOW(windows->data));
    return;
  }

  GtkWindow* window =
      GTK_WINDOW(gtk_application_window_new(GTK_APPLICATION(application)));
  restore_size(window);
  gtk_window_set_title(window, "Hanasand");

  g_autoptr(FlDartProject) project = fl_dart_project_new();
  fl_dart_project_set_dart_entrypoint_arguments(
      project, self->dart_entrypoint_arguments);

  FlView* view = fl_view_new(project);
  GdkRGBA background_color;
  // Background defaults to black, override it here if necessary, e.g. #00000000
  // for transparent.
  gdk_rgba_parse(&background_color, "#000000");
  fl_view_set_background_color(view, &background_color);
  gtk_widget_show(GTK_WIDGET(view));
  gtk_container_add(GTK_CONTAINER(window), GTK_WIDGET(view));

  // Show the window when Flutter renders.
  // Requires the view to be realized so we can start rendering.
  g_signal_connect_swapped(view, "first-frame", G_CALLBACK(first_frame_cb),
                           self);
  gtk_widget_realize(GTK_WIDGET(view));

  fl_register_plugins(FL_PLUGIN_REGISTRY(view));
  register_screen_capture(window, view);

  gtk_widget_grab_focus(GTK_WIDGET(view));
}

// Implements GApplication::local_command_line.
static gboolean my_application_local_command_line(GApplication* application,
                                                  gchar*** arguments,
                                                  int* exit_status) {
  MyApplication* self = MY_APPLICATION(application);
  // Strip out the first argument as it is the binary name.
  self->dart_entrypoint_arguments = g_strdupv(*arguments + 1);

  g_autoptr(GError) error = nullptr;
  if (!g_application_register(application, nullptr, &error)) {
    g_warning("Failed to register: %s", error->message);
    *exit_status = 1;
    return TRUE;
  }

  g_application_activate(application);
  *exit_status = 0;

  return FALSE;
}

// Implements GApplication::startup.
static void my_application_startup(GApplication* application) {
  // MyApplication* self = MY_APPLICATION(object);

  // Perform any actions required at application startup.

  G_APPLICATION_CLASS(my_application_parent_class)->startup(application);
}

// Implements GApplication::shutdown.
static void my_application_shutdown(GApplication* application) {
  // MyApplication* self = MY_APPLICATION(object);

  // Perform any actions required at application shutdown.

  G_APPLICATION_CLASS(my_application_parent_class)->shutdown(application);
}

// Implements GObject::dispose.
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
  // Set the program name to the application ID, which helps various systems
  // like GTK and desktop environments map this running application to its
  // corresponding .desktop file. This ensures better integration by allowing
  // the application to be recognized beyond its binary name.
  g_set_prgname(APPLICATION_ID);

  return MY_APPLICATION(g_object_new(my_application_get_type(),
                                     "application-id", APPLICATION_ID, "flags",
                                     static_cast<GApplicationFlags>(
                                         G_APPLICATION_HANDLES_COMMAND_LINE |
                                         G_APPLICATION_HANDLES_OPEN),
                                     nullptr));
}
