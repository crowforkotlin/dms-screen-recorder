import QtQuick
import qs.Common

QtObject {
    // Gate activation on what recording cannot work without. ffmpeg (GIF
    // output, shortened-file check) and zenity (custom value dialogs) stay
    // optional, so a missing one does not block the whole plugin.
    function check(done) {
        const required = ["wf-recorder", "slurp"];
        const script = 'for c in "$@"; do command -v "$c" >/dev/null 2>&1 && echo "$c"; done; true';
        Proc.runCommand("screenRecorderX.depCheck", ["sh", "-c", script, "sh"].concat(required), function (output) {
            const found = String(output || "").split("\n").map(line => line.trim());
            const missing = required.filter(name => found.indexOf(name) < 0);
            if (missing.length === 0) {
                done(null);
                return;
            }
            const list = missing.join(" and ");
            done({
                "title": "Install " + list,
                "details": list + (missing.length > 1 ? " are" : " is") + " not installed or not on your PATH.\n\n"
                    + "Full-screen recording needs wf-recorder; area recording additionally needs slurp.\n\n"
                    + "Arch: sudo pacman -S " + missing.join(" ") + "\n"
                    + "Debian/Ubuntu: sudo apt install " + missing.join(" ") + "\n"
                    + "Fedora: sudo dnf install " + missing.join(" ") + "\n\n"
                    + "Then re-enable this plugin. ffmpeg (GIF output) and zenity (custom value dialogs) are optional."
            });
        });
    }
}
