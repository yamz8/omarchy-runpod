import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Runpod.js" as Runpod

// A Runpod account from the Omarchy bar. The icon sits on the bar, with the
// spend rate while pods run (or the balance, or nothing, by barLabel), and it
// turns the urgent colour when the balance is low or a pod has failed. The
// panel looks like Omarchy's own (hero, rule, sections of rows, the theme's
// colours) and speaks the console's language: balance, spend rate and how
// long the balance lasts, then Pods, Serverless and Billing in the console's
// order, and, while nothing runs, the common GPUs as Deploy shows them. Each
// part opens the console page it stands for.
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
  // The console page each part of the panel stands for, as its sidebar names
  // them. With no pods, the console's own Pods page goes on to Deploy.
  readonly property string homeUrl: "https://console.runpod.io/"
  readonly property string podsUrl: "https://console.runpod.io/pods"
  readonly property string serverlessUrl: "https://console.runpod.io/serverless"
  readonly property string billingUrl: "https://console.runpod.io/user/billing"
  readonly property string deployUrl: "https://console.runpod.io/deploy"
  readonly property string storageUrl: "https://console.runpod.io/user/storage"

  readonly property int refreshMinutes: Math.max(0, Math.min(120, Math.round(Number(setting("refreshMinutes", 5)) || 0)))
  readonly property int lowBalance: Math.max(0, Math.min(10000, Math.round(Number(setting("lowBalance", 5)) || 0)))
  readonly property string barMode: String(setting("barLabel", "Spend rate"))
  // Stop and start, off unless turned on: they need an API key that may
  // change pods, and they cost or save money.
  readonly property bool allowActions: String(setting("allowActions", false)) === "true"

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
  readonly property string glyphVolume: "\u{F01BC}"
  readonly property string glyphStop: "\u{F04DB}"
  readonly property string glyphStart: "\u{F040A}"

  property var account: null
  property string errorCode: ""
  property real loadedAt: 0
  readonly property var summary: Runpod.summarize(root.account, root.lowBalance)
  readonly property bool loaded: root.account !== null
  readonly property var pods: root.loaded && root.summary.pods ? root.summary.pods : []
  readonly property var endpoints: root.loaded && root.summary.endpoints ? root.summary.endpoints : []
  readonly property var volumes: root.loaded && root.summary.volumes ? root.summary.volumes : []
  readonly property bool busy: request.running
  // A list that failed to load still shows its section, to say so.
  readonly property bool podsFailed: root.loaded && root.summary.pods === null
  readonly property bool endpointsFailed: root.loaded && root.summary.endpoints === null
  readonly property bool showPods: root.pods.length > 0 || root.podsFailed
  readonly property bool showEndpoints: root.endpoints.length > 0 || root.endpointsFailed
  readonly property bool volumesFailed: root.loaded && root.summary.volumes === null
  readonly property bool showVolumes: root.volumes.length > 0 || root.volumesFailed
  // GPU prices help in choosing what to start, so they show while nothing
  // runs; with pods up the panel is about those instead.
  readonly property bool showSpent: root.loaded && root.summary.spentMonth !== null
  // Nothing below the headline numbers at all: say so in one line, rather
  // than end the card on a rule.
  readonly property bool showNothing: root.loaded && !root.showSpent && !root.showPods && !root.showEndpoints && !root.showVolumes && !root.showGpus
  readonly property bool showGpus: root.loaded && root.summary.gpus.length > 0 && root.summary.runningPods === 0

  // The keyboard cursor over the rows, in the order they show: pods,
  // serverless endpoints, volumes, billing, then the GPUs. -1 until an
  // arrow key or the mouse picks one.
  property int cursor: -1
  readonly property int volumeStart: root.pods.length + root.endpoints.length
  readonly property int billingIndex: root.showSpent ? root.volumeStart + root.volumes.length : -1
  readonly property int gpuStart: root.volumeStart + root.volumes.length + (root.showSpent ? 1 : 0)

  // Stop and start. A pod's action waits in pendingId until Enter (or its
  // button) confirms it; actionId is the pod whose action is under way, and
  // actionErrorId the one whose last action failed, with why.
  property string pendingId: ""
  property string pendingAction: ""
  property string actionId: ""
  property string actionVerb: ""
  property string actionError: ""
  property string actionErrorId: ""
  readonly property int rowCount: root.gpuStart + (root.showGpus ? root.summary.gpus.length : 0)

  // The row item at a cursor index, to scroll it into view.
  function rowItem(index) {
    if (index < root.pods.length)
      return podRepeater.itemAt(index);
    if (index < root.pods.length + root.endpoints.length)
      return endpointRepeater.itemAt(index - root.pods.length);
    if (index < root.volumeStart + root.volumes.length)
      return volumeRepeater.itemAt(index - root.volumeStart);
    if (index === root.billingIndex)
      return billingRow;
    return gpuRepeater.itemAt(index - root.gpuStart);
  }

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
    if (index < root.pods.length)
      root.openUrl(root.podsUrl);
    else if (index < root.pods.length + root.endpoints.length)
      root.openUrl(root.serverlessUrl);
    else if (index < root.volumeStart + root.volumes.length)
      root.openUrl(root.storageUrl);
    else if (index === root.billingIndex)
      root.openUrl(root.billingUrl);
    else if (index < root.rowCount)
      root.openUrl(root.deployUrl);
  }

  function perMonth(value) {
    return strings.t("perMonth").arg(Commons.I18n.formatNumber(value, 2));
  }

  // Ask before stopping or starting a pod: the row says what will happen and
  // waits for Enter or its button.
  function askAction(pod) {
    var action = root.allowActions && !actionRequest.running ? Runpod.podAction(pod) : "";
    if (action === "")
      return;
    root.actionError = "";
    root.actionErrorId = "";
    root.pendingId = pod.id;
    root.pendingAction = action;
  }

  function cancelAction() {
    root.pendingId = "";
    root.pendingAction = "";
  }

  function runAction() {
    if (root.pendingId === "" || actionRequest.running)
      return;
    root.actionId = root.pendingId;
    root.actionVerb = root.pendingAction;
    root.cancelAction();
    actionRequest.running = true;
  }

  function settleAction(text) {
    var envelope = Runpod.parseEnvelope(text);
    if (envelope.ok) {
      // Runpod takes a few seconds to move the pod; look now and again
      // shortly, then show what it says.
      root.refresh();
      followUp.restart();
      return;
    }
    root.actionError = envelope.code;
    root.actionErrorId = root.actionId;
    root.actionId = "";
  }

  // The detail line of a pod row: what it is, or the action in hand.
  function podMeta(pod) {
    if (pod.id === root.pendingId)
      return root.pendingAction === "start" && pod.costPerHr !== null ? strings.t("confirm.startAt").arg(root.perHour(pod.costPerHr)) : strings.t("confirm." + root.pendingAction);
    if (pod.id === root.actionId)
      return strings.t(root.actionVerb === "start" ? "action.starting" : "action.stopping");
    if (pod.id === root.actionErrorId && root.actionError !== "")
      return strings.t(Runpod.errorKey(root.actionError));
    return [strings.t("status." + pod.status), pod.gpu, pod.status === "running" && pod.uptime !== null ? root.uptimeText(pod.uptime) : ""].filter(function (s) {
      return s !== "";
    }).join(" · ");
  }

  function handleKey(event) {
    if (event.key === Qt.Key_Escape) {
      if (root.pendingId !== "")
        root.cancelAction();
      else
        root.close();
      return true;
    }
    if (event.key === Qt.Key_S) {
      if (root.cursor >= 0 && root.cursor < root.pods.length)
        root.askAction(root.pods[root.cursor]);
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
      if (root.pendingId !== "")
        root.runAction();
      else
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
      root.openUrl(root.homeUrl);
      return true;
    }
    return false;
  }

  readonly property var barValue: root.loaded ? Runpod.barText(root.barMode, root.summary) : null
  readonly property string barLabel: root.barValue === null ? "" : root.barValue.kind === "money" ? root.money(root.barValue.value) : root.perHour(root.barValue.value)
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

  // The line under a GPU's name: its memory, and Community Cloud's price
  // when it is cheaper than the Secure Cloud price beside the name.
  function gpuDetail(gpu) {
    var parts = [];
    if (gpu.memory !== null)
      parts.push(strings.t("gpu.vram").arg(Commons.I18n.formatNumber(gpu.memory)));
    if (gpu.community !== null)
      parts.push(strings.t("gpu.community").arg(Commons.I18n.formatNumber(gpu.community, 2)));
    else if (gpu.communityOnly)
      parts.push(strings.t("gpu.communityOnly"));
    return parts.join(" · ");
  }

  // How long a pod has been up: minutes, then hours, then days.
  function uptimeText(seconds) {
    if (seconds >= 172800)
      return strings.tn("uptime.days", Math.floor(seconds / 86400)).arg(Commons.I18n.formatNumber(Math.floor(seconds / 86400)));
    if (seconds >= 3600)
      return strings.tn("uptime.hours", Math.floor(seconds / 3600)).arg(Commons.I18n.formatNumber(Math.floor(seconds / 3600)));
    if (seconds < 60)
      return strings.t("uptime.justStarted");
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
    // Moving to another row drops a question that was not answered.
    if (root.pendingId !== "" && !(root.cursor < root.pods.length && root.pods[root.cursor].id === root.pendingId))
      root.cancelAction();
    var item = root.rowItem(root.cursor);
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
    root.cancelAction();
    root.actionError = "";
    root.actionErrorId = "";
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

  // A second look a few seconds after a stop or start, when Runpod has
  // usually moved the pod; the row then shows its state again.
  Timer {
    id: followUp

    interval: 6000
    onTriggered: {
      root.actionId = "";
      root.refresh();
    }
  }

  Process {
    id: actionRequest

    command: [root.helperPath, root.actionVerb, root.actionId]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.settleAction(text)
    }
    stderr: StdioCollector {
      waitForEnd: true
    }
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
    contentHeight: popout.fittedContentHeight(content.implicitHeight, Style.space(680))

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
              onClicked: root.openUrl(root.homeUrl)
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
            url: root.loaded ? root.billingUrl : ""
          }

          Stat {
            width: parent.width / 3
            label: strings.t("stat.rate")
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
            id: podRepeater

            model: root.pods

            Row_ {
              required property var modelData
              required property int index

              width: podColumn.width
              rowIndex: index
              glyphText: modelData.status === "stopped" || modelData.status === "unknown" ? root.glyphDotOff : root.glyphDot
              glyphColor: root.statusColor(modelData.status)
              title: modelData.name
              meta: root.podMeta(modelData)
              metaColor: modelData.status === "error" || (modelData.id === root.actionErrorId && root.actionError !== "") ? root.urgent : modelData.id === root.pendingId ? root.foreground : root.dim
              trailing: (modelData.status === "running" || modelData.status === "starting") && modelData.costPerHr !== null ? root.perHour(modelData.costPerHr) : modelData.storageMonthly !== null ? root.perMonth(modelData.storageMonthly) : ""
              trailingColor: modelData.status === "stopped" ? root.dim : root.foreground
              actionKind: root.allowActions && modelData.id !== root.actionId ? Runpod.podAction(modelData) : ""
              confirming: modelData.id === root.pendingId
              onActionClicked: {
                if (root.pendingId === modelData.id)
                  root.runAction();
                else
                  root.askAction(modelData);
              }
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
            id: endpointRepeater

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

        // ── Storage ──────────────────────────────────────────────────────
        // Network volumes, which cost money whether or not anything uses
        // them; each opens the console's Storage page.
        PanelSectionHeader {
          visible: root.showVolumes
          text: root.volumes.length > 0 ? strings.t("card.storageCount").arg(Commons.I18n.formatNumber(root.volumes.length)) : strings.t("card.storage")
          foreground: root.foreground
          fontFamily: root.fontFamily
        }

        EmptyLine {
          visible: root.volumesFailed
          text: strings.t("card.listFailed")
        }

        Column {
          id: volumeColumn

          width: parent.width
          visible: root.volumes.length > 0
          spacing: Style.space(2)

          Repeater {
            id: volumeRepeater

            model: root.volumes

            Row_ {
              required property var modelData
              required property int index

              width: volumeColumn.width
              rowIndex: root.volumeStart + index
              glyphText: root.glyphVolume
              glyphColor: root.foreground
              title: modelData.name
              meta: [modelData.size !== null ? strings.t("volume.size").arg(Commons.I18n.formatNumber(modelData.size)) : "", modelData.dataCenter, modelData.highPerformance ? strings.t("volume.fast") : ""].filter(function (s) {
                return s !== "";
              }).join(" · ")
              metaColor: root.dim
              trailing: modelData.monthly !== null ? root.perMonth(modelData.monthly) : ""
            }
          }
        }

        // ── Billing ──────────────────────────────────────────────────────
        // After what costs money now, as Billing follows the resources in
        // the console's sidebar. The whole block opens the Billing page.
        PanelSectionHeader {
          visible: root.showSpent
          text: strings.t("card.billing")
          foreground: root.foreground
          fontFamily: root.fontFamily
        }

        CursorSurface {
          id: billingRow

          width: parent.width
          visible: root.showSpent
          hasCursor: root.cursor === root.billingIndex
          foreground: root.foreground
          implicitHeight: billingBody.implicitHeight + Style.space(12)

          MouseArea {
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onEntered: root.cursor = root.billingIndex
            onExited: if (root.cursor === root.billingIndex)
              root.cursor = -1
            onClicked: root.activate(root.billingIndex)
          }

          Column {
            id: billingBody

            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.leftMargin: Style.space(10)
            anchors.rightMargin: Style.space(10)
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

            // Runpod's billing runs about an hour behind, so a pod that just
            // started is not in Today yet. Said while something is spending,
            // when that gap shows.
            Text {
              width: parent.width
              textFormat: Text.PlainText
              wrapMode: Text.Wrap
              visible: root.summary.spending
              text: strings.t("card.billingLag")
              color: root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
            }
          }
        }

        // ── Deploy ───────────────────────────────────────────────────────
        // While nothing runs: the common GPUs as the console's Deploy page
        // shows them, each opening that page.
        PanelSeparator {
          visible: root.showGpus && (root.showSpent || root.showPods || root.showEndpoints)
          foreground: root.foreground
        }

        PanelSectionHeader {
          visible: root.showGpus
          text: strings.t("card.deploy")
          foreground: root.foreground
          fontFamily: root.fontFamily
        }

        Column {
          id: gpuColumn

          width: parent.width
          visible: root.showGpus
          spacing: Style.space(2)

          Repeater {
            id: gpuRepeater

            model: root.showGpus ? root.summary.gpus : []

            CursorSurface {
              id: gpuRow

              required property var modelData
              required property int index
              readonly property int rowIndex: root.gpuStart + index
              readonly property bool soldOut: modelData.stock === "none"

              width: gpuColumn.width
              implicitHeight: gpuBody.implicitHeight + Style.space(12)
              hasCursor: root.cursor === gpuRow.rowIndex
              foreground: root.foreground

              MouseArea {
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onEntered: root.cursor = gpuRow.rowIndex
                onExited: if (root.cursor === gpuRow.rowIndex)
                  root.cursor = -1
                onClicked: root.activate(gpuRow.rowIndex)
              }

              // Laid out like the console's GPU card: name and price on top,
              // memory and stock beneath.
              GridLayout {
                id: gpuBody

                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.leftMargin: Style.space(10)
                anchors.rightMargin: Style.space(10)
                columns: 2
                columnSpacing: Style.space(8)
                rowSpacing: Style.space(1)

                Text {
                  Layout.fillWidth: true
                  textFormat: Text.PlainText
                  elide: Text.ElideRight
                  text: gpuRow.modelData.name
                  color: gpuRow.soldOut ? root.dim : root.foreground
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.body
                }

                Text {
                  Layout.alignment: Qt.AlignRight
                  textFormat: Text.PlainText
                  text: gpuRow.modelData.price === null ? "—" : root.perHour(gpuRow.modelData.price)
                  color: gpuRow.soldOut ? root.dim : root.foreground
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.bodySmall
                }

                Text {
                  Layout.fillWidth: true
                  textFormat: Text.PlainText
                  elide: Text.ElideRight
                  text: root.gpuDetail(gpuRow.modelData)
                  color: root.dim
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.caption
                }

                Item {
                  Layout.alignment: Qt.AlignRight | Qt.AlignVCenter
                  implicitWidth: gpuRow.soldOut ? soldOutText.implicitWidth : meter.implicitWidth
                  implicitHeight: soldOutText.implicitHeight

                  StockMeter {
                    id: meter

                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    visible: !gpuRow.soldOut
                    filled: Runpod.stockBars(gpuRow.modelData.stock)
                  }

                  Text {
                    id: soldOutText

                    anchors.right: parent.right
                    visible: gpuRow.soldOut
                    textFormat: Text.PlainText
                    text: strings.t("stock.none")
                    color: root.urgent
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.caption
                  }
                }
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
    property color trailingColor: root.foreground
    // "stop" or "start" when the row offers that action; confirming while it
    // waits for a yes.
    property string actionKind: ""
    property bool confirming: false

    signal actionClicked

    implicitHeight: rowBody.implicitHeight + Style.space(12)
    hasCursor: root.cursor === row.rowIndex
    foreground: root.foreground

    // Hover follows the pointer over the action button too, so the cursor
    // stays on the row while it is pressed.
    HoverHandler {
      cursorShape: Qt.PointingHandCursor
      onHoveredChanged: {
        if (hovered)
          root.cursor = row.rowIndex;
        else if (root.cursor === row.rowIndex)
          root.cursor = -1;
      }
    }

    MouseArea {
      anchors.fill: parent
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

      // A fixed-width glyph column, so names line up whichever icon a row has.
      Text {
        Layout.alignment: Qt.AlignVCenter
        Layout.preferredWidth: Style.space(14)
        horizontalAlignment: Text.AlignHCenter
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
        visible: row.trailing !== "" && !row.confirming
        textFormat: Text.PlainText
        text: row.trailing
        color: row.trailingColor
        font.family: root.fontFamily
        font.pixelSize: Style.font.bodySmall
      }

      // Stop or start: a glyph while the row has the cursor, the word itself
      // while it waits for a yes, so a second click confirms.
      Rectangle {
        Layout.alignment: Qt.AlignVCenter
        visible: row.actionKind !== "" && (row.hasCursor || row.confirming)
        implicitWidth: actionLabel.implicitWidth + Style.space(12)
        implicitHeight: actionLabel.implicitHeight + Style.space(6)
        radius: Style.space(4)
        color: actionArea.containsMouse || row.confirming ? Util.alpha(root.foreground, 0.12) : "transparent"
        border.width: 1
        border.color: Util.alpha(row.actionKind === "stop" && row.confirming ? root.urgent : root.foreground, 0.35)

        Text {
          id: actionLabel

          anchors.centerIn: parent
          textFormat: Text.PlainText
          text: row.confirming ? strings.t("button." + row.actionKind) : (row.actionKind === "stop" ? root.glyphStop : root.glyphStart)
          color: row.actionKind === "stop" && row.confirming ? root.urgent : root.foreground
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
        }

        MouseArea {
          id: actionArea

          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onClicked: row.actionClicked()
        }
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

  // A headline number over its small label. With a url it opens that page,
  // as the balance in the console's top bar opens Billing.
  component Stat: Item {
    id: stat

    property string label: ""
    property string value: ""
    property color valueColor: root.foreground
    property string url: ""

    implicitHeight: statColumn.implicitHeight

    Column {
      id: statColumn

      spacing: Style.space(2)

      Text {
        textFormat: Text.PlainText
        text: stat.value
        color: stat.valueColor
        font.family: root.fontFamily
        font.pixelSize: Style.font.heading
        font.bold: true
      }

      Text {
        textFormat: Text.PlainText
        text: stat.label
        color: root.dim
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        font.letterSpacing: 1
      }
    }

    MouseArea {
      width: statColumn.implicitWidth
      height: statColumn.implicitHeight
      enabled: stat.url !== ""
      cursorShape: Qt.PointingHandCursor
      onClicked: root.openUrl(stat.url)
    }
  }

  // Runpod's stock level as the console draws it, three bars filled from the
  // left (high 3, medium 2, low 1), in the theme's accent.
  component StockMeter: Row {
    property int filled: 0

    spacing: Style.space(3)

    Repeater {
      model: 3

      Rectangle {
        required property int index

        width: Style.space(10)
        height: Style.space(4)
        radius: height / 2
        color: index < parent.filled ? Commons.Color.accent : Util.alpha(root.foreground, 0.15)
      }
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
