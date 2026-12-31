pragma ComponentBehavior: Bound

import QtQuick
import MiaoPic

MContextMenu {
    id: openWithMenu

    property string primaryId: ""
    signal requestPickEditor(string assetId)

    title: qsTr("打开方式")
    leadingIconName: "external"
    autoFitWidth: true
    implicitWidth: 224

    Instantiator {
        model: AssetContextController.externalEditors
        delegate: MContextMenuItem {
            id: edItem
            required property int index
            required property var modelData
            leadingIconName: edItem.index === 0 ? "external" : ""
            text: String(edItem.modelData.name)
            onTriggered: AssetContextController.openWithEditor(openWithMenu.primaryId, String(edItem.modelData.path))
        }
        onObjectAdded: (index, object) => openWithMenu.insertItem(index, object)
        onObjectRemoved: (index, object) => openWithMenu.removeItem(object)
    }

    MContextSeparator { visible: AssetContextController.externalEditors.length > 0 }

    MContextMenuItem {
        leadingIconName: "external"
        text: qsTr("默认应用")
        onTriggered: TransferController.openWithDefaultApp(openWithMenu.primaryId)
    }
    MContextMenuItem {
        text: qsTr("选择应用...")
        onTriggered: AssetContextController.openWithSystemPicker(openWithMenu.primaryId)
    }
    MContextMenuItem {
        leadingIconName: "plus"
        text: qsTr("添加外部编辑器...")
        onTriggered: openWithMenu.requestPickEditor(openWithMenu.primaryId)
    }
}
