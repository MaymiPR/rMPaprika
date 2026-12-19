// Settings for rmPaprika. Lives on the reMarkable at
//   /home/root/.config/rmpaprika/config.qml
// url:   the address of your rmfakecloud-rs followed by /paprika, without a slash at the end
// token: the token its Paprika page made for the app
import QtQuick 2.5

QtObject {
    property string url: "https://cloud.example.com/paprika"
    property string token: "paste-the-token-here"
}
