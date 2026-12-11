import QtQuick
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Runpod.js" as Runpod

// A Runpod account from the Omarchy bar: the balance, or the hourly spend
// while pods run, in the urgent colour when the balance is low or a pod has
// failed. A click opens a card with the pods and serverless endpoints.
// It only ever reads: every call goes through bin/runpod, which runs three
// read-only runpodctl commands.
BarWidget {
  id: root

  moduleName: "yamz8.runpod"
  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  readonly property string helperPath: decodeURIComponent(String(Qt.resolvedUrl("bin/runpod")).replace(/^file:\/\//, ""))
  // bin/runpod caps each runpodctl answer at 1 MiB; anything this long was cut.
  readonly property int maxBytes: 4 * 1024 * 1024
  readonly property string consoleUrl: "https://www.runpod.io/console/pods"

  readonly property int refreshMinutes: Math.max(0, Math.min(120, Math.round(Number(setting("refreshMinutes", 5)) || 0)))
  readonly property int lowBalance: Math.max(0, Math.min(10000, Math.round(Number(setting("lowBalance", 5)) || 0)))

  // md-expansion_card_variant: a GPU card.
  readonly property string glyph: "\u{F0FB2}"
  readonly property string glyphRefresh: "\u{F0450}"
  readonly property string glyphOpen: "\u{F03CC}"
  readonly property string glyphDot: "\u{F0765}"

  property var account: null
  property string errorCode: ""
  property real loadedAt: 0
  property bool popupOpen: false
  readonly property var summary: Runpod.summarize(root.account, root.lowBalance)
  readonly property bool loaded: root.account !== null

  readonly property color cardText: Commons.Color.popups.text
  // Secondary text: part of the way from the text colour to the card's
  // background, so it stays lighter than the values on light themes too.
  readonly property color cardDim: Util.mix(root.cardText, Commons.Color.popups.background, 0.42)
  readonly property color urgent: root.bar ? root.bar.urgent : Commons.Color.urgent
  readonly property string fontFamily: root.bar ? root.bar.fontFamily : Style.font.family

  function close() {
    root.popupOpen = false
  }

  function money(value) {
    return strings.t("money").arg(Commons.I18n.formatNumber(value, 2))
  }

  function perHour(value) {
    return strings.t("perHour").arg(Commons.I18n.formatNumber(value, 2))
  }

  function refresh() {
    if (!request.running)
      request.running = true
  }

  function settle(text) {
    var envelope = text.length >= root.maxBytes
      ? { ok: false, code: "OVERSIZED" }
      : Runpod.parseEnvelope(text)
    if (envelope.ok) {
      root.account = envelope.data
      root.errorCode = ""
      root.loadedAt = Date.now()
    } else {
      root.errorCode = envelope.code
    }
  }

  readonly property string label: {
    if (!root.loaded || root.summary.balance === null)
      return root.glyph
    if (root.summary.spending)
      return root.glyph + "  " + root.perHour(root.summary.spendPerHr)
    return root.glyph + "  " + root.money(root.summary.balance)
  }

  readonly property string tooltip: {
    if (root.errorCode !== "" && !root.loaded)
      return strings.t("tooltip.error").arg(strings.t(Runpod.errorKey(root.errorCode)))
    if (!root.loaded || root.summary.balance === null)
      return strings.t("tooltip.loading")
    if (root.summary.failedPods > 0)
      return strings.tn("tooltip.failed", root.summary.failedPods).arg(Commons.I18n.formatNumber(root.summary.failedPods))
    if (root.summary.lowBalance)
      return strings.t("tooltip.low").arg(Commons.I18n.formatNumber(root.summary.balance, 2)).arg(Commons.I18n.formatNumber(root.lowBalance))
    if (root.summary.runningPods > 0)
      return strings.tn("tooltip.running", root.summary.runningPods).arg(Commons.I18n.formatNumber(root.summary.runningPods)).arg(Commons.I18n.formatNumber(root.summary.spendPerHr || 0, 2))
    return strings.t("tooltip.idle").arg(Commons.I18n.formatNumber(root.summary.balance, 2))
  }

  function lastingText(hours) {
    if (hours >= 48)
      return strings.tn("card.days", Math.floor(hours / 24)).arg(Commons.I18n.formatNumber(Math.floor(hours / 24)))
    var whole = Math.floor(hours)
    return strings.tn("card.hours", whole).arg(Commons.I18n.formatNumber(whole))
  }

  function statusColor(status) {
    if (status === "running")
      return Commons.Color.accent
    if (status === "error")
      return root.urgent
    return root.cardDim
  }

  onPopupOpenChanged: if (root.popupOpen) root.refresh()
  Component.onCompleted: root.refresh()

  Translations {
    id: strings
    directory: Qt.resolvedUrl("i18n")
  }

  // Background refresh, every refreshMinutes; 0 turns it off, and the card
  // still refreshes whenever it opens.
  Timer {
    interval: Math.max(1, root.refreshMinutes) * 60000
    running: root.refreshMinutes > 0
    repeat: true
    onTriggered: root.refresh()
  }

  Process {
    id: request

    command: [root.helperPath, "summary"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.settle(text)
    }
    stderr: StdioCollector {
      waitForEnd: true
    }
  }

  WidgetButton {
    id: button

    anchors.fill: parent
    bar: root.bar
    text: root.label
    active: root.loaded && root.summary.alert
    tooltipText: root.tooltip
    onPressed: function (mouseButton) {
      if (mouseButton === Qt.RightButton)
        root.refresh()
      else
        root.popupOpen = !root.popupOpen
    }
  }

  PopupCard {
    id: popup

    anchorItem: root
    bar: root.bar
    owner: root
    open: root.popupOpen
    contentWidth: popup.fittedContentWidth(Style.space(320))
    contentHeight: popup.fittedContentHeight(column.implicitHeight)

    Column {
      id: column

      width: parent.width
      spacing: Style.space(8)

      // Title, and when the numbers were read.
      Item {
        width: parent.width
        height: titleText.implicitHeight

        Text {
          id: titleText

          anchors.left: parent.left
          textFormat: Text.PlainText
          text: strings.t("card.title")
          color: root.cardText
          font.family: root.fontFamily
          font.pixelSize: Style.font.subtitle
          font.bold: true
        }

        Text {
          anchors.right: parent.right
          anchors.baseline: titleText.baseline
          textFormat: Text.PlainText
          text: request.running ? strings.t("card.loading")
            : root.loadedAt > 0 ? strings.t("card.updated").arg(new Date(root.loadedAt).toLocaleTimeString(Qt.locale(Commons.I18n.formatLocale), Locale.ShortFormat))
            : ""
          color: root.cardDim
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
        }
      }

      Text {
        width: parent.width
        visible: root.errorCode !== ""
        textFormat: Text.PlainText
        wrapMode: Text.Wrap
        text: strings.t(Runpod.errorKey(root.errorCode))
        color: root.urgent
        font.family: root.fontFamily
        font.pixelSize: Style.font.bodySmall
      }

      // Balance, spend, and how long the balance lasts at that spend.
      Grid {
        visible: root.loaded
        columns: 2
        columnSpacing: Style.space(16)
        rowSpacing: Style.space(4)

        Text {
          textFormat: Text.PlainText
          text: strings.t("card.balance")
          color: root.cardDim
          font.family: root.fontFamily
          font.pixelSize: Style.font.body
        }
        Text {
          textFormat: Text.PlainText
          text: root.summary.balance === null ? "—" : root.money(root.summary.balance)
          color: root.summary.lowBalance ? root.urgent : root.cardText
          font.family: root.fontFamily
          font.pixelSize: Style.font.body
          font.bold: true
        }
        Text {
          textFormat: Text.PlainText
          text: strings.t("card.spend")
          color: root.cardDim
          font.family: root.fontFamily
          font.pixelSize: Style.font.body
        }
        Text {
          textFormat: Text.PlainText
          text: root.summary.spendPerHr === null ? "—" : root.perHour(root.summary.spendPerHr)
          color: root.cardText
          font.family: root.fontFamily
          font.pixelSize: Style.font.body
        }
        Text {
          visible: root.summary.hoursLeft !== null
          textFormat: Text.PlainText
          text: strings.t("card.left")
          color: root.cardDim
          font.family: root.fontFamily
          font.pixelSize: Style.font.body
        }
        Text {
          visible: root.summary.hoursLeft !== null
          textFormat: Text.PlainText
          text: root.summary.hoursLeft === null ? "" : root.lastingText(root.summary.hoursLeft)
          color: root.cardText
          font.family: root.fontFamily
          font.pixelSize: Style.font.body
        }
      }

      Text {
        visible: root.loaded && root.summary.lowBalance
        textFormat: Text.PlainText
        text: strings.t("card.low").arg(Commons.I18n.formatNumber(root.lowBalance))
        color: root.urgent
        font.family: root.fontFamily
        font.pixelSize: Style.font.bodySmall
      }

      PanelSeparator {
        visible: root.loaded
        width: parent.width
        foreground: root.cardText
      }

      // Pods: failed first, then running, starting, stopped.
      Text {
        visible: root.loaded
        textFormat: Text.PlainText
        text: strings.t("card.pods") + (root.summary.pods && root.summary.pods.length > 0 ? "  " + Commons.I18n.formatNumber(root.summary.pods.length) : "")
        color: root.cardDim
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        font.bold: true
      }

      Text {
        visible: root.loaded && (!root.summary.pods || root.summary.pods.length === 0)
        textFormat: Text.PlainText
        text: root.summary.pods ? strings.t("card.noPods") : strings.t("card.listFailed")
        color: root.cardDim
        font.family: root.fontFamily
        font.pixelSize: Style.font.bodySmall
      }

      Repeater {
        model: root.loaded && root.summary.pods ? root.summary.pods : []

        Item {
          id: podRow

          required property var modelData

          width: column.width
          height: podText.implicitHeight

          Text {
            id: podDot

            anchors.left: parent.left
            anchors.top: parent.top
            textFormat: Text.PlainText
            text: root.glyphDot
            color: root.statusColor(podRow.modelData.status)
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            topPadding: Style.space(3)
          }

          Column {
            id: podText

            anchors.left: podDot.right
            anchors.leftMargin: Style.space(8)
            anchors.right: podCost.left
            anchors.rightMargin: Style.space(8)
            spacing: Style.space(1)

            Text {
              width: parent.width
              textFormat: Text.PlainText
              text: podRow.modelData.name
              color: root.cardText
              font.family: root.fontFamily
              font.pixelSize: Style.font.body
              elide: Text.ElideRight
            }
            Text {
              width: parent.width
              textFormat: Text.PlainText
              text: strings.t("status." + podRow.modelData.status) + (podRow.modelData.gpu !== "" ? " · " + podRow.modelData.gpu : "")
              color: podRow.modelData.status === "error" ? root.urgent : root.cardDim
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              elide: Text.ElideRight
            }
          }

          Text {
            id: podCost

            anchors.right: parent.right
            anchors.top: parent.top
            textFormat: Text.PlainText
            text: (podRow.modelData.status === "running" || podRow.modelData.status === "starting") && podRow.modelData.costPerHr !== null ? root.perHour(podRow.modelData.costPerHr) : ""
            color: root.cardText
            font.family: root.fontFamily
            font.pixelSize: Style.font.body
          }
        }
      }

      PanelSeparator {
        visible: root.loaded
        width: parent.width
        foreground: root.cardText
      }

      Text {
        visible: root.loaded
        textFormat: Text.PlainText
        text: strings.t("card.endpoints") + (root.summary.endpoints && root.summary.endpoints.length > 0 ? "  " + Commons.I18n.formatNumber(root.summary.endpoints.length) : "")
        color: root.cardDim
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        font.bold: true
      }

      Text {
        visible: root.loaded && (!root.summary.endpoints || root.summary.endpoints.length === 0)
        textFormat: Text.PlainText
        text: root.summary.endpoints ? strings.t("card.noEndpoints") : strings.t("card.listFailed")
        color: root.cardDim
        font.family: root.fontFamily
        font.pixelSize: Style.font.bodySmall
      }

      Repeater {
        model: root.loaded && root.summary.endpoints ? root.summary.endpoints : []

        Item {
          id: endpointRow

          required property var modelData

          width: column.width
          height: endpointName.implicitHeight

          Text {
            id: endpointName

            anchors.left: parent.left
            anchors.right: endpointWorkers.left
            anchors.rightMargin: Style.space(8)
            textFormat: Text.PlainText
            text: endpointRow.modelData.name
            color: root.cardText
            font.family: root.fontFamily
            font.pixelSize: Style.font.body
            elide: Text.ElideRight
          }

          Text {
            id: endpointWorkers

            anchors.right: parent.right
            anchors.baseline: endpointName.baseline
            textFormat: Text.PlainText
            text: endpointRow.modelData.workersMin !== null && endpointRow.modelData.workersMax !== null
              ? strings.t("card.workers").arg(Commons.I18n.formatNumber(endpointRow.modelData.workersMin)).arg(Commons.I18n.formatNumber(endpointRow.modelData.workersMax))
              : ""
            color: root.cardDim
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
          }
        }
      }

      PanelSeparator {
        width: parent.width
        foreground: root.cardText
      }

      Row {
        spacing: Style.space(6)

        Button {
          iconText: root.glyphRefresh
          text: strings.t("button.refresh")
          foreground: root.cardText
          enabled: !request.running
          opacity: enabled ? 1 : 0.5
          onClicked: root.refresh()
        }

        Button {
          iconText: root.glyphOpen
          text: strings.t("button.console")
          foreground: root.cardText
          onClicked: {
            root.close()
            if (root.bar)
              root.bar.run("omarchy-launch-browser " + root.consoleUrl)
          }
        }
      }
    }
  }
}
