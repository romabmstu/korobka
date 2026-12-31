# Layout of the disk image window, for dmgbuild (https://dmgbuild.readthedocs.io).
# dmgbuild writes the Finder settings itself, so it works without a screen.
import os.path

application = defines["app"]  # noqa: F821 (provided by dmgbuild)
appname = os.path.basename(application)

format = "UDZO"
filesystem = "HFS+"
files = [application]
symlinks = {"Applications": "/Applications"}

background = defines["background"]  # noqa: F821
window_rect = ((200, 140), (600, 400))
icon_size = 120
text_size = 13
icon_locations = {appname: (160, 180), "Applications": (440, 180)}

default_view = "icon-view"
show_status_bar = False
show_tab_view = False
show_toolbar = False
show_pathbar = False
show_sidebar = False
show_icon_preview = False
arrange_by = None
