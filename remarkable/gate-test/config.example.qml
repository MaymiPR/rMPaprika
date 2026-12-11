// Settings for rMPaprika. Lives on the reMarkable at
//   /home/root/.config/rmpaprika/config.qml
// url:   the rMPaprika Server's address, without a slash at the end
// token: RMPAPRIKA_API_TOKEN from the server's .env on your server
import QtQuick 2.5

QtObject {
    property string url: "https://rmpaprika.example.com"
    property string token: "paste-the-token-here"
}
