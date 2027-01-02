# dmgbuild settings for Portgas.dmg. Positions are the centres of the icons, in window points.
application = "build/Portgas.app"

files = [application]
symlinks = {"Applications": "/Applications"}

icon = "build/dmg/DriveIcon.icns"  # the volume icon, drawn by dmg/render-drive-icon.swift
background = "build/dmg/background.tiff"

window_rect = ((200, 200), (660, 432))  # the 400 pt background plus a 32 pt title bar
default_view = "icon-view"
show_status_bar = False
show_tab_view = False
show_toolbar = False
show_pathbar = False
show_sidebar = False

icon_size = 116
text_size = 13
# 15 pt above the middle, so each icon and the name under it (142 to 288 at y = 200) are centred
# together: 127 pt above the icons, 127 pt below the names.
icon_locations = {
    "Portgas.app": (174, 185),
    "Applications": (486, 185),
}

format = "UDZO"
