#!/bin/bash

# Kill already running duplicate process
_ps="waybar mako swaybg"
for _prs in $_ps; do
    if [ "$(pidof "${_prs}")" ]; then
         killall -9 "${_prs}"
    fi
 done

# Start our applications
swaybg --output '*' --mode center  --image $CONFIGROOT/bgs/emperor-tamarin.jpg &
mako &
waybar &
foot --server &

# DISPLAY defaults to :0 (dwl's lazy XWayland socket) so dbus/systemd-spawned
# apps, e.g. nautilus' .desktop handlers, also reach X clients
exec dbus-update-activation-environment --systemd WAYLAND_DISPLAY DISPLAY=${DISPLAY:-:0} XDG_CURRENT_DESKTOP=wlroots
