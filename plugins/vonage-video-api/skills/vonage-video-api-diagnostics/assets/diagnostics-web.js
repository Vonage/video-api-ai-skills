// Vonage Video web diagnostics recorder, from the vonage-video-api-diagnostics skill.
// Drop-in and read-only: it listens to SDK events and reads statistics, and never changes the call.
// Nothing leaves the browser unless the app sends the bundle somewhere itself.
//
//   const diag = createVonageDiagnostics(OT, { sdkPackage: '@vonage/client-sdk-video', sdkVersion: '2.36.0', appVersion: '1.4.2' });
//   diag.watchSession(session, projectId);   // before session.connect(); projectId: Application ID or OpenTok API key
//   diag.watchPublisher(publisher);          // right after OT.initPublisher()
//   diag.watchSubscriber(subscriber);        // right after session.subscribe()
//   const bundle = await diag.bundle();      // JSON-safe object for a support ticket
//
// An ES module: import { createVonageDiagnostics } from './diagnostics-web.js'. In a page, load it with
// <script type="module"> from http(s) or localhost (browsers block module scripts on file://).
// Statistics need a client SDK whose getRtcStatsReport() returns a promise; every version in
// known-issues-web.md does. Events work on any 2.x version.

export function createVonageDiagnostics(OT, options) {
  const opts = Object.assign({ maxEvents: 500, logLevel: null, sdkPackage: null, sdkVersion: null, appVersion: null }, options);
  const startedAt = new Date().toISOString();
  const events = [];
  // A Vonage Video project is identified by an Application ID (a UUID), an OpenTok project by an API key.
  const ids = { applicationId: null, apiKey: null, sessionId: null, connectionId: null, publisherStreamIds: [], subscriberStreamIds: [] };
  let session = null;
  const publishers = new Set();
  const subscribers = new Set();

  // Raise SDK console logging only when asked: DEBUG is verbose and can slow low-end devices.
  if (opts.logLevel != null && typeof OT.setLogLevel === 'function') OT.setLogLevel(opts.logLevel);

  function record(source, type, fields) {
    events.push(Object.assign({ t: new Date().toISOString(), source: source, type: type }, fields));
    if (events.length > opts.maxEvents) events.splice(0, events.length - opts.maxEvents);
  }

  function addId(list, id) {
    if (id && list.indexOf(id) === -1) list.push(id);
  }

  // Every SDK error also arrives here, with its numeric code and title.
  OT.on('exception', function (e) {
    record('OT', 'exception', { code: e.code, title: e.title, message: e.message });
  });

  function watchSession(s, projectId) {
    session = s;
    ids.sessionId = s.sessionId;
    if (projectId) {
      if (/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(projectId)) ids.applicationId = projectId;
      else ids.apiKey = projectId;
    }
    s.on({
      sessionConnected: function () {
        ids.connectionId = s.connection && s.connection.connectionId;
        record('session', 'sessionConnected', { connectionId: ids.connectionId });
      },
      sessionReconnecting: function () { record('session', 'sessionReconnecting', {}); },
      sessionReconnected: function () { record('session', 'sessionReconnected', {}); },
      sessionDisconnected: function (e) { record('session', 'sessionDisconnected', { reason: e.reason }); },
      connectionCreated: function (e) { record('session', 'connectionCreated', { connectionId: e.connection.connectionId }); },
      connectionDestroyed: function (e) { record('session', 'connectionDestroyed', { connectionId: e.connection.connectionId, reason: e.reason }); },
      streamCreated: function (e) { record('session', 'streamCreated', { streamId: e.stream.streamId, videoType: e.stream.videoType }); },
      streamDestroyed: function (e) { record('session', 'streamDestroyed', { streamId: e.stream.streamId, reason: e.reason }); },
      cpuPerformanceChanged: function (e) { record('session', 'cpuPerformanceChanged', { state: e.cpuPerformanceState }); },
    });
    return s;
  }

  function watchPublisher(p) {
    publishers.add(p);
    p.on({
      streamCreated: function (e) {
        addId(ids.publisherStreamIds, e.stream.streamId);
        record('publisher', 'streamCreated', { streamId: e.stream.streamId });
      },
      streamDestroyed: function (e) { record('publisher', 'streamDestroyed', { streamId: e.stream && e.stream.streamId, reason: e.reason }); },
      accessAllowed: function () { record('publisher', 'accessAllowed', {}); },
      accessDenied: function (e) { record('publisher', 'accessDenied', { deniedSources: e.deniedSources }); },
      mediaStopped: function (e) { record('publisher', 'mediaStopped', { kind: e.track ? e.track.kind : null }); },
      videoDisableWarning: function () { record('publisher', 'videoDisableWarning', {}); },
      videoDisabled: function (e) { record('publisher', 'videoDisabled', { reason: e.reason }); },
      videoEnabled: function (e) { record('publisher', 'videoEnabled', { reason: e.reason }); },
      videoQualityChanged: function (e) { record('publisher', 'videoQualityChanged', { reason: e.reason }); },
      networkConditionChanged: function () { record('publisher', 'networkConditionChanged', {}); },
      destroyed: function () { publishers.delete(p); record('publisher', 'destroyed', {}); },
    });
    return p;
  }

  function watchSubscriber(sub) {
    subscribers.add(sub);
    const streamId = sub.stream && sub.stream.streamId;
    addId(ids.subscriberStreamIds, streamId);
    sub.on({
      connected: function () { record('subscriber', 'connected', { streamId: streamId }); },
      disconnected: function () { record('subscriber', 'disconnected', { streamId: streamId }); },
      destroyed: function (e) { subscribers.delete(sub); record('subscriber', 'destroyed', { streamId: streamId, reason: e.reason }); },
      videoDisabled: function (e) { record('subscriber', 'videoDisabled', { streamId: streamId, reason: e.reason }); },
      videoEnabled: function (e) { record('subscriber', 'videoEnabled', { streamId: streamId, reason: e.reason }); },
      videoQualityChanged: function (e) { record('subscriber', 'videoQualityChanged', { streamId: streamId, reason: e.reason }); },
      audioBlocked: function () { record('subscriber', 'audioBlocked', { streamId: streamId }); },
      encryptionSecretMismatch: function () { record('subscriber', 'encryptionSecretMismatch', { streamId: streamId }); },
    });
    return sub;
  }

  // Summarises one standard RTCStatsReport: ICE path and transport state, never IP addresses.
  function summariseReport(report) {
    const byId = new Map();
    report.forEach(function (stat) { byId.set(stat.id, stat); });
    let pair = null;
    let transport = null;
    byId.forEach(function (stat) {
      if (stat.type === 'transport') {
        transport = stat;
        if (stat.selectedCandidatePairId) pair = byId.get(stat.selectedCandidatePairId) || pair;
      }
    });
    if (!pair) {
      byId.forEach(function (stat) {
        if (stat.type === 'candidate-pair' && (stat.selected || (stat.nominated && stat.state === 'succeeded'))) pair = stat;
      });
    }
    function candidate(id) {
      const c = id && byId.get(id);
      return c ? {
        candidateType: c.candidateType,          // host, srflx, prflx, relay
        protocol: c.protocol,                    // udp or tcp
        relayProtocol: c.relayProtocol || null,  // udp, tcp or tls when candidateType is relay
        networkType: c.networkType || null,
      } : null;
    }
    return {
      iceState: transport ? transport.iceState || null : null,
      dtlsState: transport ? transport.dtlsState || null : null,
      selectedPairChanges: transport ? transport.selectedCandidatePairChanges || null : null,
      pairState: pair ? pair.state : null,
      currentRoundTripTime: pair ? pair.currentRoundTripTime || null : null,
      availableOutgoingBitrate: pair ? pair.availableOutgoingBitrate || null : null,
      local: pair ? candidate(pair.localCandidateId) : null,
      remote: pair ? candidate(pair.remoteCandidateId) : null,
    };
  }

  // How media flows right now for each publisher and subscriber: direct or relayed, UDP or TCP/TLS.
  async function iceSummary() {
    const result = { publishers: [], subscribers: [] };
    for (const p of publishers) {
      try {
        const containers = await p.getRtcStatsReport();
        for (const c of containers) {
          result.publishers.push(Object.assign({ streamId: p.stream && p.stream.streamId, subscriberId: c.subscriberId || null }, summariseReport(c.rtcStatsReport)));
        }
      } catch (e) {
        result.publishers.push({ streamId: p.stream && p.stream.streamId, error: e && (e.name || e.message) });
      }
    }
    for (const s of subscribers) {
      try {
        const report = await s.getRtcStatsReport();
        result.subscribers.push(Object.assign({ streamId: s.stream && s.stream.streamId }, summariseReport(report)));
      } catch (e) {
        result.subscribers.push({ streamId: s.stream && s.stream.streamId, error: e && (e.name || e.message) });
      }
    }
    return result;
  }

  // Asks the SDK to file a client-side report. Give the returned ID to Vonage support.
  async function reportIssue() {
    const reportId = await OT.reportIssue();
    record('OT', 'reportIssue', { reportId: reportId });
    return reportId;
  }

  async function bundle(extra) {
    let ice = null;
    try { ice = await iceSummary(); } catch (e) { ice = { error: e && (e.name || e.message) }; }
    const nav = typeof navigator !== 'undefined' ? navigator : {};
    return {
      createdAt: new Date().toISOString(),
      recordingSince: startedAt,
      sdkPackage: opts.sdkPackage,
      sdkVersion: opts.sdkVersion,
      appVersion: opts.appVersion,
      ids: JSON.parse(JSON.stringify(ids)),
      environment: {
        userAgent: nav.userAgent || null,
        online: typeof nav.onLine === 'boolean' ? nav.onLine : null,
        connectionType: nav.connection ? nav.connection.effectiveType || null : null,
        secureContext: typeof isSecureContext === 'boolean' ? isSecureContext : null,
        systemRequirements: typeof OT.checkSystemRequirements === 'function' ? OT.checkSystemRequirements() : null,
      },
      sessionState: session ? { connected: !!(session.connection && session.connection.connectionId) } : null,
      ice: ice,
      events: events.slice(),
      notes: extra || null,
    };
  }

  return { watchSession, watchPublisher, watchSubscriber, iceSummary, reportIssue, bundle, events, ids };
}
