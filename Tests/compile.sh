#!/bin/sh
set -eu
products="$1/Build/Products/Debug"
mac="$products/Caronte.app/Contents/MacOS"
cmark="$1/SourcePackages/checkouts/swift-cmark"
xcrun swiftc -F "$products" -I "$products" \
    -Xcc "-I$cmark/src/include" \
    -Xcc "-fmodule-map-file=$cmark/src/include/module.modulemap" \
    -Xcc "-fmodule-map-file=$cmark/extensions/include/module.modulemap" \
    -Xlinker -rpath -Xlinker "$mac/../Frameworks" \
    -Xlinker -rpath -Xlinker "$mac" \
    "$mac/Caronte.debug.dylib" "$2" -o "$3"
