/* QtSystemInfo's ScreenSaver uses Xlib without checking that there is an X
 * display; on Wayland the application crashes. Replaces the two methods of
 * QScreenSaver: bool screenSaverEnabled() const, void setScreenSaverEnabled(bool) */
#include <stdbool.h>
bool _ZNK12QScreenSaver18screenSaverEnabledEv(void*s){(void)s;return true;}
void _ZN12QScreenSaver21setScreenSaverEnabledEb(void*s,bool e){(void)s;(void)e;}
