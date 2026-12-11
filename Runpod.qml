import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Runpod.js" as Runpod

// A Runpod account from the Omarchy bar. The icon alone sits on the bar; while
// pods run it carries the hourly spend, and it turns the urgent colour when
// the balance is low or a pod has failed. The panel, built like Omarchy's own
// (hero, rule, sections of rows), leads with balance, burn rate and time left,
// then this month's spend, the pods and serverless endpoints, and, while
// nothing runs, what the common GPUs cost right now.
// It only ever reads: every call goes through bin/runpod, which runs
// read-only runpodctl commands.
Panel {
  id: root

  moduleName: "yamz8.runpod"
  ipcTarget: "yamz8.runpod"

  implicitWidth: barButton.implicitWidth
  implicitHeight: barButton.implicitHeight

  readonly property string helperPath: decodeURIComponent(String(Qt.resolvedUrl("bin/runpod")).replace(/^file:\/\//, ""))
  // bin/runpod caps each runpodctl answer at 1 MiB; anything this long was cut.
  readonly property int maxBytes: 4 * 1024 * 1024
  readonly property string consoleUrl: "https://www.runpod.io/console/pods"
  readonly property string serverlessUrl: "https://www.runpod.io/console/serverless"
  readonly property string billingUrl: "https://www.runpod.io/console/user/billing"

  readonly property int refreshMinutes: Math.max(0, Math.min(120, Math.round(Number(setting("refreshMinutes", 5)) || 0)))
  readonly property int lowBalance: Math.max(0, Math.min(10000, Math.round(Number(setting("lowBalance", 5)) || 0)))

  readonly property color foreground: bar ? bar.foreground : Commons.Color.foreground
  readonly property color urgent: bar ? bar.urgent : Commons.Color.urgent
  // Secondary text: part of the way from the text colour to the panel's
  // background, so it stays lighter than the values on light themes too.
  readonly property color dim: Util.mix(root.foreground, Commons.Color.popups.background, 0.42)
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family

  // Material Design glyphs from the Nerd Font, as the built-in panels use.
  readonly property string glyphOpen: "\u{F03CC}"
  readonly property string glyphDot: "\u{F0765}"
  readonly property string glyphDotOff: "\u{F0766}"
  readonly property string glyphEndpoint: "\u{F0163}"
  readonly property string glyphWarning: "\u{F0026}"

  property var account: null
  property string errorCode: ""
  property real loadedAt: 0
  readonly property var summary: Runpod.summarize(root.account, root.lowBalance)
  readonly property bool loaded: root.account !== null
  readonly property var pods: root.loaded && root.summary.pods ? root.summary.pods : []
  readonly property var endpoints: root.loaded && root.summary.endpoints ? root.summary.endpoints : []
  readonly property bool busy: request.running
  // A list that failed to load still shows its section, to say so.
  readonly property bool podsFailed: root.loaded && root.summary.pods === null
  readonly property bool endpointsFailed: root.loaded && root.summary.endpoints === null
  readonly property bool showPods: root.pods.length > 0 || root.podsFailed
  readonly property bool showEndpoints: root.endpoints.length > 0 || root.endpointsFailed
  // GPU prices help in choosing what to start, so they show while nothing
  // runs; with pods up the panel is about those instead.
  readonly property bool showSpent: root.loaded && root.summary.spentMonth !== null
  // Nothing below the headline numbers at all: say so in one line, rather
  // than end the card on a rule.
  readonly property bool showNothing: root.loaded && !root.showSpent && !root.showPods && !root.showEndpoints && !root.showGpus
  readonly property bool showGpus: root.loaded && root.summary.gpus.length > 0 && root.summary.runningPods === 0

  // The keyboard cursor over the rows, pods first: -1 until an arrow key or
  // the mouse picks one.
  property int cursor: -1
  readonly property int rowCount: root.pods.length + root.endpoints.length

  function money(value) {
    return strings.t("money").arg(Commons.I18n.formatNumber(value, 2));
  }

  function perHour(value) {
    return strings.t("perHour").arg(Commons.I18n.formatNumber(value, 2));
  }

  function timeLabel(ms) {
    return new Date(ms).toLocaleTimeString(Qt.locale(Commons.I18n.formatLocale), Locale.ShortFormat);
  }

  function refresh() {
    if (!request.running)
      request.running = true;
  }

  function openUrl(url) {
    root.close();
    if (root.bar)
      root.bar.run("omarchy-launch-browser " + url);
  }

  function settle(text) {
    var envelope = text.length >= root.maxBytes ? {
      ok: false,
      code: "OVERSIZED"
    } : Runpod.parseEnvelope(text);
    if (envelope.ok) {
      root.account = envelope.data;
      root.errorCode = "";
      root.loadedAt = Date.now();
    } else {
      root.errorCode = envelope.code;
    }
    if (root.cursor >= root.rowCount)
      root.cursor = root.rowCount - 1;
  }

  function activate(index) {
    if (index < 0)
      return;
    root.openUrl(index < root.pods.length ? root.consoleUrl : root.serverlessUrl);
  }

  function handleKey(event) {
    if (event.key === Qt.Key_Escape) {
      root.close();
      return true;
    }
    if (event.key === Qt.Key_Down || event.key === Qt.Key_J) {
      if (root.rowCount > 0)
        root.cursor = Math.min(root.rowCount - 1, root.cursor + 1);
      return true;
    }
    if (event.key === Qt.Key_Up || event.key === Qt.Key_K) {
      if (root.rowCount > 0)
        root.cursor = Math.max(0, root.cursor - 1);
      return true;
    }
    if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
      root.activate(root.cursor);
      return true;
    }
    if (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab) {
      root.switchPanel(event.key === Qt.Key_Backtab ? -1 : 1);
      return true;
    }
    if (event.key === Qt.Key_R) {
      root.refresh();
      return true;
    }
    if (event.key === Qt.Key_O) {
      root.openUrl(root.consoleUrl);
      return true;
    }
    return false;
  }

  readonly property string barLabel: root.loaded && root.summary.spending ? root.perHour(root.summary.spendPerHr) : ""
  // What the bar shows. It holds still while the panel is open: a label that
  // changes width moves the panel's anchor, and the panel closes when it does.
  property string shownLabel: ""
  onBarLabelChanged: if (!root.opened)
    root.shownLabel = root.barLabel

  readonly property string tooltip: {
    if (root.errorCode !== "")
      return strings.t("tooltip.error").arg(strings.t(Runpod.errorKey(root.errorCode)));
    if (!root.loaded || root.summary.balance === null)
      return strings.t("tooltip.loading");
    if (root.summary.failedPods > 0)
      return strings.tn("tooltip.failed", root.summary.failedPods).arg(Commons.I18n.formatNumber(root.summary.failedPods));
    if (root.summary.lowBalance)
      return strings.t("tooltip.low").arg(Commons.I18n.formatNumber(root.summary.balance, 2)).arg(Commons.I18n.formatNumber(root.lowBalance));
    if (root.summary.runningPods > 0)
      return strings.tn("tooltip.running", root.summary.runningPods).arg(Commons.I18n.formatNumber(root.summary.runningPods)).arg(Commons.I18n.formatNumber(root.summary.spendPerHr || 0, 2));
    return strings.t("tooltip.idle").arg(Commons.I18n.formatNumber(root.summary.balance, 2));
  }

  readonly property string heroMeta: {
    // The box under the rule says what went wrong; the header stays short.
    if (root.errorCode !== "" && !root.loaded)
      return strings.t("hero.error");
    if (!root.loaded)
      return strings.t("hero.loading");
    // A refresh failed after an earlier one worked: keep the numbers, but say
    // they are old and why.
    if (root.errorCode !== "")
      return strings.t("hero.stale").arg(root.timeLabel(root.loadedAt));
    if (root.summary.runningPods > 0)
      return strings.tn("hero.running", root.summary.runningPods).arg(Commons.I18n.formatNumber(root.summary.runningPods)).arg(root.timeLabel(root.loadedAt));
    return strings.t("hero.updated").arg(root.timeLabel(root.loadedAt));
  }

  // Where this month's spend went, naming only what cost something; left out
  // when it all went to one kind, since the total already says that.
  readonly property string breakdownText: {
    var s = root.summary, parts = [];
    if (s.monthPods > 0.005)
      parts.push(strings.t("part.pods").arg(root.money(s.monthPods)));
    if (s.monthServerless > 0.005)
      parts.push(strings.t("part.serverless").arg(root.money(s.monthServerless)));
    if (s.monthStorage > 0.005)
      parts.push(strings.t("part.storage").arg(root.money(s.monthStorage)));
    return parts.length > 1 ? parts.join(" · ") : "";
  }

  // How long a pod has been up: minutes, then hours, then days.
  function uptimeText(seconds) {
    if (seconds >= 172800)
      return strings.tn("uptime.days", Math.floor(seconds / 86400)).arg(Commons.I18n.formatNumber(Math.floor(seconds / 86400)));
    if (seconds >= 3600)
      return strings.tn("uptime.hours", Math.floor(seconds / 3600)).arg(Commons.I18n.formatNumber(Math.floor(seconds / 3600)));
    return strings.tn("uptime.minutes", Math.floor(seconds / 60)).arg(Commons.I18n.formatNumber(Math.floor(seconds / 60)));
  }

  function lastingText(hours) {
    if (hours >= 48)
      return strings.tn("card.days", Math.floor(hours / 24)).arg(Commons.I18n.formatNumber(Math.floor(hours / 24)));
    var whole = Math.floor(hours);
    return strings.tn("card.hours", whole).arg(Commons.I18n.formatNumber(whole));
  }

  function statusColor(status) {
    // Filled and bright while it runs, red when it failed, hollow and dim
    // otherwise. Themes have no green to lean on, and their accent can sit
    // close to the urgent colour.
    if (status === "running" || status === "starting")
      return root.foreground;
    if (status === "error")
      return root.urgent;
    return root.dim;
  }

  // Keep the keyboard cursor's row in view, scrolling the panel as the
  // built-in Dropbox panel does.
  onCursorChanged: {
    if (root.cursor < 0)
      return;
    var item = root.cursor < root.pods.length ? podColumn.children[root.cursor] : endpointColumn.children[root.cursor - root.pods.length];
    if (!item)
      return;
    var margin = Style.space(6);
    var top = item.mapToItem(flick.contentItem, 0, 0).y;
    var bottom = top + item.height;
    var maxY = Math.max(0, flick.contentHeight - flick.height);
    if (top < flick.contentY + margin)
      flick.contentY = Math.max(0, top - margin);
    else if (bottom > flick.contentY + flick.height - margin)
      flick.contentY = Math.min(maxY, bottom + margin - flick.height);
  }

  onOpenedChanged: {
    root.cursor = -1;
    flick.contentY = 0;
    if (!root.opened)
      root.shownLabel = root.barLabel;
    if (root.opened)
      root.refresh();
  }
  Component.onCompleted: root.refresh()

  Translations {
    id: strings

    directory: Qt.resolvedUrl("i18n")
  }

  // Background refresh, every refreshMinutes; 0 turns it off, and the panel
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

  BarIconButton {
    id: barButton

    anchors.fill: parent
    bar: root.bar
    labelText: root.shownLabel
    active: root.loaded && root.summary.alert
    tooltipText: root.tooltip
    // Runpod's mark at the bar's icon size, as GoDaddy draws its own.
    iconComponent: Component {
      Item {
        RunpodMark {
          anchors.centerIn: parent
          size: Style.bar.iconCanvas
          color: barButton.active ? root.urgent : root.barForeground
        }
      }
    }
    onPressed: function (mouseButton) {
      if (mouseButton === Qt.RightButton)
        root.refresh();
      else
        root.toggle();
    }
  }

  KeyboardPanel {
    id: popout

    anchorItem: barButton
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: pageKeys
    contentWidth: popout.fittedContentWidth(Style.space(380))
    contentHeight: popout.fittedContentHeight(content.implicitHeight, Style.space(560))

    Item {
      id: pageKeys

      Keys.priority: Keys.BeforeItem
      Keys.onPressed: function (event) {
        if (root.handleKey(event))
          event.accepted = true;
      }
    }

    Flickable {
      id: flick

      anchors.fill: parent
      contentWidth: width
      contentHeight: content.implicitHeight
      clip: true
      boundsBehavior: Flickable.StopAtBounds
      flickableDirection: Flickable.VerticalFlick
      interactive: contentHeight > height
      ScrollBar.vertical: ScrollBar {
        policy: ScrollBar.AsNeeded
      }

      Column {
        id: content

        width: flick.width
        spacing: Style.space(12)

        // ── Header ───────────────────────────────────────────────────────
        PanelHero {
          width: parent.width
          title: strings.t("hero.title")
          meta: root.heroMeta
          foreground: root.foreground
          fontFamily: root.fontFamily
          iconComponent: Component {
            Item {
              implicitWidth: Style.font.display
              implicitHeight: Style.font.display

              RunpodMark {
                anchors.centerIn: parent
                size: Math.round(Style.font.display * 0.9)
                color: root.foreground
              }
            }
          }

          // One control in the corner, as the built-in panels have. The
          // panel refreshes whenever it opens; r and right-click do too.
          trailingControl: Component {
            HeroButton {
              glyph: root.glyphOpen
              tooltip: strings.t("button.console")
              fontFamily: root.fontFamily
              onClicked: root.openUrl(root.consoleUrl)
            }
          }
        }

        PanelSeparator {
          foreground: root.foreground
        }

        // ── Can't read the account ───────────────────────────────────────
        CursorSurface {
          width: parent.width
          visible: root.errorCode !== ""
          bordered: true
          foreground: root.foreground
          implicitHeight: errorRow.implicitHeight + Style.space(28)

          RowLayout {
            id: errorRow

            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.margins: Style.space(14)
            spacing: Style.space(10)

            Text {
              Layout.alignment: Qt.AlignTop
              textFormat: Text.PlainText
              text: root.glyphWarning
              color: root.urgent
              font.family: root.fontFamily
              font.pixelSize: Style.font.icon
            }

            Text {
              Layout.fillWidth: true
              textFormat: Text.PlainText
              wrapMode: Text.Wrap
              text: strings.t(Runpod.errorKey(root.errorCode))
              color: root.foreground
              font.family: root.fontFamily
              font.pixelSize: Style.font.body
            }
          }
        }

        // ── Headline numbers ─────────────────────────────────────────────
        // Shown from the first open, as dim dashes until the account loads,
        // so the card has its shape at once instead of growing into it.
        Row {
          width: parent.width
          visible: root.loaded || root.errorCode === ""

          Stat {
            width: parent.width / 3
            label: strings.t("stat.balance")
            value: root.summary.balance === null ? "—" : root.money(root.summary.balance)
            valueColor: !root.loaded ? root.dim : root.summary.lowBalance ? root.urgent : root.foreground
          }

          Stat {
            width: parent.width / 3
            label: strings.t("stat.burn")
            value: !root.loaded ? "—" : root.summary.spending ? root.perHour(root.summary.spendPerHr) : strings.t("stat.idle")
            valueColor: root.summary.spending ? root.foreground : root.dim
          }

          Stat {
            width: parent.width / 3
            label: strings.t("stat.left")
            value: root.summary.hoursLeft === null ? "—" : root.lastingText(root.summary.hoursLeft)
            valueColor: root.summary.hoursLeft !== null && root.summary.hoursLeft < 24 ? root.urgent : (root.summary.hoursLeft === null ? root.dim : root.foreground)
          }
        }

        PanelSeparator {
          visible: root.loaded
          foreground: root.foreground
        }

        // ── Spent ────────────────────────────────────────────────────────
        PanelSectionHeader {
          visible: root.showSpent
          text: strings.t("card.spent")
          foreground: root.foreground
          fontFamily: root.fontFamily
        }

        Column {
          width: parent.width
          visible: root.showSpent
          spacing: Style.spacing.labelGap

          InfoPair {
            label: strings.t("card.today")
            value: root.summary.spentToday === null ? "—" : root.money(root.summary.spentToday)
          }

          InfoPair {
            label: strings.t("card.month")
            value: root.summary.spentMonth === null ? "—" : root.money(root.summary.spentMonth)
          }

          Text {
            width: parent.width
            textFormat: Text.PlainText
            elide: Text.ElideRight
            visible: text !== ""
            text: root.breakdownText
            color: root.dim
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
          }
        }

        EmptyLine {
          visible: root.showNothing
          text: strings.t("card.nothing")
        }

        // ── Pods ─────────────────────────────────────────────────────────
        PanelSectionHeader {
          visible: root.showPods
          text: root.pods.length > 0 ? strings.t("card.podsCount").arg(Commons.I18n.formatNumber(root.pods.length)) : strings.t("card.pods")
          foreground: root.foreground
          fontFamily: root.fontFamily
        }

        EmptyLine {
          visible: root.podsFailed
          text: strings.t("card.listFailed")
        }

        Column {
          id: podColumn

          width: parent.width
          visible: root.pods.length > 0
          spacing: Style.space(2)

          Repeater {
            model: root.pods

            Row_ {
              required property var modelData
              required property int index

              width: podColumn.width
              rowIndex: index
              glyphText: modelData.status === "stopped" || modelData.status === "unknown" ? root.glyphDotOff : root.glyphDot
              glyphColor: root.statusColor(modelData.status)
              title: modelData.name
              meta: [strings.t("status." + modelData.status), modelData.gpu, modelData.status === "running" && modelData.uptime !== null ? root.uptimeText(modelData.uptime) : ""].filter(function (s) {
                return s !== "";
              }).join(" · ")
              metaColor: modelData.status === "error" ? root.urgent : root.dim
              trailing: (modelData.status === "running" || modelData.status === "starting") && modelData.costPerHr !== null ? root.perHour(modelData.costPerHr) : ""
            }
          }
        }

        // ── Serverless ───────────────────────────────────────────────────
        PanelSectionHeader {
          visible: root.showEndpoints
          text: root.endpoints.length > 0 ? strings.t("card.endpointsCount").arg(Commons.I18n.formatNumber(root.endpoints.length)) : strings.t("card.endpoints")
          foreground: root.foreground
          fontFamily: root.fontFamily
        }

        EmptyLine {
          visible: root.endpointsFailed
          text: strings.t("card.listFailed")
        }

        Column {
          id: endpointColumn

          width: parent.width
          visible: root.endpoints.length > 0
          spacing: Style.space(2)

          Repeater {
            model: root.endpoints

            Row_ {
              required property var modelData
              required property int index

              width: endpointColumn.width
              rowIndex: root.pods.length + index
              glyphText: root.glyphEndpoint
              glyphColor: root.foreground
              title: modelData.name
              meta: modelData.workersMin !== null && modelData.workersMax !== null ? strings.t("card.workers").arg(Commons.I18n.formatNumber(modelData.workersMin)).arg(Commons.I18n.formatNumber(modelData.workersMax)) : ""
              metaColor: root.dim
              trailing: ""
            }
          }
        }

        // ── GPUs now ─────────────────────────────────────────────────────
        PanelSeparator {
          visible: root.showGpus && (root.showSpent || root.showPods || root.showEndpoints)
          foreground: root.foreground
        }

        PanelSectionHeader {
          visible: root.showGpus
          text: strings.t("card.gpus")
          foreground: root.foreground
          fontFamily: root.fontFamily
        }

        Column {
          width: parent.width
          visible: root.showGpus
          spacing: Style.spacing.labelGap

          Repeater {
            model: root.summary.gpus

            RowLayout {
              required property var modelData

              width: parent ? parent.width : 0
              spacing: Style.space(8)

              Text {
                Layout.fillWidth: true
                textFormat: Text.PlainText
                elide: Text.ElideRight
                text: modelData.memory === null ? modelData.name : strings.t("gpu.name").arg(modelData.name).arg(Commons.I18n.formatNumber(modelData.memory))
                color: modelData.stock === "none" ? root.dim : root.foreground
                font.family: root.fontFamily
                font.pixelSize: Style.font.bodySmall
              }

              Text {
                textFormat: Text.PlainText
                text: strings.t("stock." + modelData.stock)
                color: modelData.stock === "none" ? root.urgent : modelData.stock === "low" ? root.dim : root.foreground
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
              }

              Text {
                Layout.preferredWidth: Style.space(64)
                horizontalAlignment: Text.AlignRight
                textFormat: Text.PlainText
                text: modelData.price === null ? "—" : root.perHour(modelData.price)
                color: modelData.stock === "none" ? root.dim : root.foreground
                font.family: root.fontFamily
                font.pixelSize: Style.font.bodySmall
              }
            }
          }
        }
      }
    }
  }

  // A pod or endpoint: glyph, name over a detail line, and a value at the end.
  // Clicking opens it in Runpod's console.
  component Row_: CursorSurface {
    id: row

    property int rowIndex: 0
    property string glyphText: ""
    property color glyphColor: root.foreground
    property string title: ""
    property string meta: ""
    property color metaColor: root.dim
    property string trailing: ""

    implicitHeight: rowBody.implicitHeight + Style.space(12)
    hasCursor: root.cursor === row.rowIndex
    foreground: root.foreground

    MouseArea {
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onEntered: root.cursor = row.rowIndex
      onExited: if (root.cursor === row.rowIndex)
        root.cursor = -1
      onClicked: root.activate(row.rowIndex)
    }

    RowLayout {
      id: rowBody

      anchors.left: parent.left
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      anchors.leftMargin: Style.space(10)
      anchors.rightMargin: Style.space(10)
      spacing: Style.space(10)

      Text {
        Layout.alignment: Qt.AlignVCenter
        textFormat: Text.PlainText
        text: row.glyphText
        color: row.glyphColor
        font.family: root.fontFamily
        font.pixelSize: Style.font.bodySmall
      }

      ColumnLayout {
        Layout.fillWidth: true
        spacing: Style.space(1)

        Text {
          Layout.fillWidth: true
          textFormat: Text.PlainText
          text: row.title
          color: root.foreground
          font.family: root.fontFamily
          font.pixelSize: Style.font.body
          elide: Text.ElideRight
        }

        Text {
          Layout.fillWidth: true
          visible: row.meta !== ""
          textFormat: Text.PlainText
          text: row.meta
          color: row.metaColor
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          elide: Text.ElideRight
        }
      }

      Text {
        Layout.alignment: Qt.AlignVCenter
        visible: row.trailing !== ""
        textFormat: Text.PlainText
        text: row.trailing
        color: root.foreground
        font.family: root.fontFamily
        font.pixelSize: Style.font.bodySmall
      }
    }
  }

  component EmptyLine: Text {
    width: parent ? parent.width : 0
    textFormat: Text.PlainText
    color: root.dim
    font.family: root.fontFamily
    font.pixelSize: Style.font.body
    horizontalAlignment: Text.AlignHCenter
  }

  // A headline number over its small label.
  component Stat: Column {
    property string label: ""
    property string value: ""
    property color valueColor: root.foreground

    spacing: Style.space(2)

    Text {
      textFormat: Text.PlainText
      text: parent.value
      color: parent.valueColor
      font.family: root.fontFamily
      font.pixelSize: Style.font.heading
      font.bold: true
    }

    Text {
      textFormat: Text.PlainText
      text: parent.label
      color: root.dim
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
      font.letterSpacing: 1
    }
  }

  // A label and its value on one line, as Dropbox's panel lays them out.
  component InfoPair: RowLayout {
    property string label: ""
    property string value: ""
    property color valueColor: root.foreground

    width: parent ? parent.width : 0
    spacing: Style.space(8)

    Text {
      Layout.fillWidth: true
      textFormat: Text.PlainText
      text: parent.label
      color: root.dim
      font.family: root.fontFamily
      font.pixelSize: Style.font.bodySmall
      elide: Text.ElideRight
    }

    Text {
      textFormat: Text.PlainText
      text: parent.value
      color: parent.valueColor
      font.family: root.fontFamily
      font.pixelSize: Style.font.bodySmall
    }
  }
}
