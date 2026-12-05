// SPDX-License-Identifier: LGPL-2.0-or-later

import QtQuick

ListView {
    property string pluginType
    property var inputData
    signal finished()
    function createJob(index) {}
}
