#pragma once

#include <flutter_linux/flutter_linux.h>
#include <gtk/gtk.h>

void register_screen_capture(GtkWindow* window, FlView* view);
