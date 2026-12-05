local process = require("process")

local app = "build/NotulaPlayground.app"
process.run { "swift", "build", "-c", "release", "--product", "NotulaPlayground" }
process.run { "rm", "-rf", app }
process.run { "mkdir", "-p", app .. "/Contents/MacOS", app .. "/Contents/Resources" }
process.run { "cp", ".build/release/NotulaPlayground", app .. "/Contents/MacOS/NotulaPlayground" }
process.run { "cp", "Support/Playground-Info.plist", app .. "/Contents/Info.plist" }
process.run {
    "sh", "-c",
    'set -e; for bundle in .build/release/*.bundle; do if [ -e "$bundle" ]; then cp -R "$bundle" "$1/"; fi; done',
    "--", app .. "/Contents/Resources",
}
process.run { "codesign", "--force", "--sign", "-", app }
print(app)
return 0
