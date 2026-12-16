# For Scripts/test.sh and Scripts/shot.sh, run from the repo's root: builds one of project.yml's
# command-line tools and puts its path in TOOL. A build that fails shows Xcode's errors and stops.
export PATH="/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"

build_tool() {
    local derived=build.noindex/tools log=build.noindex/$1.log
    mkdir -p build.noindex
    xcodegen generate -q
    if ! xcodebuild -project PitWall.xcodeproj -scheme "$1" -configuration Debug -destination "platform=macOS" \
        -derivedDataPath "$derived" CODE_SIGNING_ALLOWED=NO build -quiet >"$log" 2>&1; then
        # Compiler errors start with the file; anything else (a missing tool, signing) is in the log
        grep -E "^(/[^ ]*|error|xcodebuild): (error|.*error):?" "$log" | sort -u >&2 || cat "$log" >&2
        exit 1
    fi
    TOOL=$derived/Build/Products/Debug/$1
}
