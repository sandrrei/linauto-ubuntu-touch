import QtQuick 2.12
import QtPositioning 5.6

// Position of the phone, only for the weather: GPS on until there is a position,
// then again every half hour.
Item {
    signal found(real lat, real lon)
    PositionSource {
        id: gps
        active: true; updateInterval: 5000
        Component.onCompleted: console.log("WEATHER position service", name, "valid", valid)
        onSourceErrorChanged: console.log("WEATHER position error", sourceError)
        onPositionChanged: if (position.latitudeValid && position.longitudeValid) {
            active = false; console.log("WEATHER position received"); found(position.coordinate.latitude, position.coordinate.longitude) }
    }
    Timer { interval: 1800000; running: true; repeat: true; onTriggered: gps.active = true }
}
