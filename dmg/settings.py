# dmgbuild settings for Portgas.dmg. Positions are the centres of the icons, in window points.
application = "build/Portgas.app"

files = [application]
symlinks = {"Applications": "/Applications"}

icon = "Resources/AppIcon.icns"  # the volume icon
background = "build/dmg/background.tiff"

window_rect = ((200, 200), (660, 400))
default_view = "icon-view"
show_status_bar = False
show_tab_view = False
show_toolbar = False
show_pathbar = False
show_sidebar = False

icon_size = 116
text_size = 13
icon_locations = {
    "Portgas.app": (174, 200),
    "Applications": (486, 200),
}

format = "UDZO"
