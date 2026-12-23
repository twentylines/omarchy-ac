import QtQuick
import qs.Commons
import qs.Commons as Commons

Item {
  id: root

  property string text: ""
  property string fontFamily: Style.font.family
  property real fontSize: Style.font.display
  property color color: Commons.Color.foreground
  property bool bold: false

  readonly property int renderedFontSize: Math.max(1, Math.round(root.fontSize))
  readonly property real inkWidth: Math.max(1, glyphMetrics.tightBoundingRect.width)
  readonly property real inkHeight: Math.max(1, glyphMetrics.tightBoundingRect.height)
  // TextMetrics reports the vertical tight bound from the baseline, while a
  // Text item's y coordinate starts at its top edge.
  readonly property real inkTop: glyph.baselineOffset + glyphMetrics.tightBoundingRect.y

  Canvas {
    id: snowflake
    visible: root.text === "󰜗"
    anchors.centerIn: parent
    anchors.alignWhenCentered: false
    width: root.renderedFontSize * 2
    height: width
    scale: 0.5
    property color stroke: root.color

    onStrokeChanged: requestPaint()
    onWidthChanged: requestPaint()
    onVisibleChanged: if (visible) requestPaint()
    onPaint: {
      const ctx = getContext("2d")
      ctx.reset()
      ctx.translate(width / 2, height / 2)
      ctx.scale(width / 24, height / 24)
      ctx.strokeStyle = stroke
      ctx.lineWidth = 2
      ctx.lineCap = "round"
      ctx.beginPath()
      for (let i = 0; i < 6; ++i) {
        ctx.moveTo(0, -4)
        ctx.lineTo(0, -7)
        ctx.moveTo(-2, -9)
        ctx.lineTo(0, -7)
        ctx.lineTo(2, -9)
        ctx.moveTo(0, -4)
        ctx.rotate(Math.PI / 3)
        ctx.lineTo(0, -4)
      }
      ctx.stroke()
    }
  }

  TextMetrics {
    id: glyphMetrics
    font: glyph.font
    renderType: glyph.renderType
    text: root.text
  }

  Text {
    id: glyph
    visible: !snowflake.visible
    x: Math.round((root.width - root.inkWidth) / 2 - glyphMetrics.tightBoundingRect.x)
    y: Math.round((root.height - root.inkHeight) / 2 - root.inkTop)
    textFormat: Text.PlainText
    text: root.text
    color: root.color
    font.family: root.fontFamily
    font.pixelSize: root.renderedFontSize
    font.bold: root.bold
    renderType: Text.NativeRendering
  }
}
