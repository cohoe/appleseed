. "$HOME/.swiftly/env.sh"
# env.sh only prepends when the dir is absent from PATH, and /etc/zprofile's path_helper
# pushes inherited entries behind /usr/bin. Force swiftly first so it beats /usr/bin/swift.
path=("$SWIFTLY_BIN_DIR" ${path:#$SWIFTLY_BIN_DIR})
