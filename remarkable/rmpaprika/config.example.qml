// Settings for rmPaprika. Lives on the reMarkable at
//   /home/root/.config/rmpaprika/config.qml
// The Paprika page of rmfakecloud-rs writes this file for you (Download config.qml).
// url:   the address of your rmfakecloud-rs followed by /paprika, without a slash at the end
// token: the token that page made for the app
// tickedLast, scrolling, awakeTimers: optional starting values for the three choices on the app's
//             settings screen (ticked grocery items go to the bottom; long lists scroll instead of pages;
//             the screen stays on while a timer runs, with the Keep awake mod, on unless set to false).
//             Once a choice is made in the app and the reMarkable can store it, the stored one wins.
// debugShots: for testing only, off unless set to true. Each screen the app opens is saved as a picture in
//             /home/root/screenshots, through the rm-shot xovi extension when the reMarkable has it.
import QtQuick 2.5

QtObject {
    property string url: "https://cloud.example.com/paprika"
    property string token: "paste-the-token-here"
    property bool tickedLast: false
    property bool scrolling: false
    property bool awakeTimers: true
    property bool debugShots: false
}
