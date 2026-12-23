import QtQuick
import ".."
import "../Model.js" as Model

// the center's list: stock Toast cards, grouped per app, placed from Model.layout
// so inserts, groups opening and dismissals all animate as plain moves
Item {
  id: stack

  required property var theme
  property var model: null
  property int fadeAfter: 0
  property var expanded: ({})
  property double now: 0
  property var actionsFor: function(key) { return [] }

  signal cardActivated(int index)
  signal cardDismissed(int index)
  signal cardDeed(int index, var deed)
  signal groupToggled(string key)
  signal groupCleared(string key)

  property int revision: 0
  property var heights: ({})
  property int heightsRev: 0

  readonly property var layoutData: compute(revision, heightsRev, expanded, fadeAfter)

  width: theme.cardWidth
  height: layoutData.height

  function compute() {
    var count = model ? model.count : 0
    var rows = []
    var map = []
    var hs = []
    for (var i = 0; i < count; i++) {
      var r = model.get(i)
      if (!r || r.leaving) continue
      rows.push({ appKey: r.appKey, appLabel: r.appLabel })
      map.push(i)
      hs.push(heights[r.key] || 0)
    }
    var out = Model.layout({
      rows: rows, heights: hs, groupByApp: true, expanded: expanded, maxGroups: 0,
      gap: theme.gap, sliver: theme.sliver, headerHeight: theme.pillHeight,
      overflowHeight: 0, fadeAfter: fadeAfter
    })
    var cards = []
    for (var c = 0; c < count; c++) cards.push(null)
    for (var k = 0; k < map.length; k++) cards[map[k]] = out.cards[k]
    return { cards: cards, headers: out.headers, height: out.height }
  }

  function reportHeight(key, h) {
    if (!key || !(h > 0) || heights[key] === h) return
    var next = {}
    for (var k in heights) next[k] = heights[k]
    next[key] = h
    heights = next
    heightsRev++
  }

  function pruneHeights() {
    if (!model) return
    var keep = {}
    for (var i = 0; i < model.count; i++) {
      var r = model.get(i)
      if (r && heights[r.key]) keep[r.key] = heights[r.key]
    }
    heights = keep
  }

  Connections {
    target: stack.model
    function onRowsInserted() { stack.revision++ }
    function onRowsRemoved() { stack.pruneHeights(); stack.revision++ }
    function onRowsMoved() { stack.revision++ }
    function onModelReset() { stack.pruneHeights(); stack.revision++ }
    function onDataChanged() { stack.revision++ }
  }

  Repeater {
    model: stack.model

    delegate: Item {
      id: slot
      required property int index
      required property var model

      readonly property var live: stack.layoutData.cards[index] || null
      property var held: null
      readonly property var spot: model.leaving ? (held || live) : (live || held)
      readonly property bool back: !!spot && !spot.front && !spot.expanded
      readonly property bool collapsedFront: !!spot && spot.front && !spot.expanded && spot.groupSize > 1
      property bool entered: false

      onLiveChanged: if (live && !model.leaving) held = live

      width: stack.width
      height: card.height
      x: model.leaving ? stack.theme.px(28) : 0
      y: spot ? spot.y : 0
      z: spot ? spot.z : 0
      opacity: !entered || model.leaving || !spot ? 0 : spot.opacity
      scale: spot ? spot.scale : 1
      transformOrigin: Item.Top
      visible: opacity > 0.001
      enabled: !model.leaving && !!spot && spot.visible

      transform: Translate {
        y: slot.entered ? 0 : -8
        Behavior on y { NumberAnimation { duration: stack.theme.motion; easing.type: Easing.OutQuint } }
      }

      Behavior on y {
        enabled: slot.entered
        NumberAnimation { duration: stack.theme.motion; easing.type: Easing.OutQuint }
      }
      Behavior on x { NumberAnimation { duration: 160; easing.type: Easing.InCubic } }
      Behavior on opacity { NumberAnimation { duration: slot.model.leaving ? 150 : 240; easing.type: Easing.OutCubic } }
      Behavior on scale { NumberAnimation { duration: stack.theme.motion; easing.type: Easing.OutQuint } }

      Component.onCompleted: Qt.callLater(function() { slot.entered = true })

      HoverHandler { id: hover }

      Toast {
        id: card
        row: slot.model
        theme: stack.theme
        label: slot.model.appLabel + (slot.collapsedFront ? " (" + slot.spot.groupSize + ")" : "")
        siteIcon: slot.model.siteIcon
        baseWidth: stack.width
        minWidth: stack.width
        maxWidth: stack.width
        place: ({ y: 0, scale: 1, opacity: 1, z: 1, front: !slot.back, hidden: false })
        expanded: !!slot.spot && slot.spot.expanded
        sole: true
        paused: true
        now: stack.now
        hovered: hover.hovered && !slot.back
        showActions: card.expanded ? card.hovered : card.place.front
        hoverX: hover.point.position.x
        hoverY: hover.point.position.y
        actions: slot.model.live ? stack.actionsFor(slot.model.key) : []
        drawnHeight: slot.back && slot.spot ? slot.spot.h : targetHeight

        onTargetHeightChanged: if (!slot.back) stack.reportHeight(slot.model.key, targetHeight)
        Component.onCompleted: stack.reportHeight(slot.model.key, targetHeight)

        onActivated: {
          if (slot.collapsedFront) stack.groupToggled(slot.spot.groupKey)
          else stack.cardActivated(slot.index)
        }
        onDismissed: stack.cardDismissed(slot.index)
        onActionInvoked: function(identifier) { stack.cardDeed(slot.index, { kind: "action", value: identifier }) }
        onExecInvoked: function(index) { stack.cardDeed(slot.index, { kind: "exec", value: index }) }
        onCodeCopied: function(code) { stack.cardDeed(slot.index, { kind: "code", value: code }) }
      }
    }
  }

  Repeater {
    model: stack.layoutData.headers

    delegate: Rectangle {
      id: header
      required property var modelData
      property bool entered: false

      width: stack.width
      height: stack.theme.pillHeight
      y: modelData.y
      z: 1000
      radius: stack.theme.round(height)
      color: stack.theme.glass
      border.width: stack.theme.borderWidth
      border.color: stack.theme.border
      opacity: entered ? 1 : 0

      Behavior on opacity { NumberAnimation { duration: 220 } }
      Behavior on y { NumberAnimation { duration: stack.theme.motion; easing.type: Easing.OutQuint } }
      Component.onCompleted: Qt.callLater(function() { header.entered = true })

      Row {
        anchors.left: parent.left
        anchors.leftMargin: stack.theme.px(14)
        anchors.verticalCenter: parent.verticalCenter
        spacing: stack.theme.px(8)

        Text {
          id: headerLabel
          text: header.modelData.label
          textFormat: Text.PlainText
          font.family: stack.theme.font
          font.pixelSize: stack.theme.bodySize
          font.weight: Font.DemiBold
          color: stack.theme.fg
        }

        Text {
          anchors.baseline: headerLabel.baseline
          text: String(header.modelData.count)
          textFormat: Text.PlainText
          font.family: stack.theme.font
          font.pixelSize: stack.theme.smallSize
          color: stack.theme.faint
        }
      }

      Row {
        anchors.right: parent.right
        anchors.rightMargin: stack.theme.px(4)
        anchors.verticalCenter: parent.verticalCenter
        spacing: stack.theme.px(4)

        PillButton {
          theme: stack.theme
          label: "Show less"
          glyph: stack.theme.glyphUp
          height: stack.theme.px(24)
          onClicked: stack.groupToggled(header.modelData.key)
        }
        PillButton {
          theme: stack.theme
          label: "Clear"
          height: stack.theme.px(24)
          onClicked: stack.groupCleared(header.modelData.key)
        }
      }
    }
  }
}
