#!/bin/bash
# How an app is updated: a copy of its data, a try of the new version on that copy, the change itself, and the way back.
# Read by src/tidy after src/tidy-registry.sh (which version there is) and src/tidy-apps.sh (what an app is made of).
# Functions only. What became of an app is told by app_done, app_failed, app_skipped, app_down, app_up and app_moving of src/tidy.
