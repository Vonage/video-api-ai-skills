// Template: Vonage Video client replacing Twilio `connect()` + local tracks.
// Adapt to the app's module system, framework, and DOM layout; keep its code style.
const OT = require('@vonage/client-sdk-video');

// onState('reconnecting' | 'connected' | 'disconnected', reason) drives the app's call UI.
async function joinRoom(roomName, onState = () => {}) {
  const res = await fetch(`/token?roomName=${encodeURIComponent(roomName)}`);
  if (!res.ok) throw new Error(`Token request failed: ${res.status}`);
  const { applicationId, sessionId, token, identity } = await res.json();

  // initSession returns the same Session for a sessionId on every call, with the handlers added
  // by earlier calls still attached. This call's handlers are removed when it ends, so joining
  // the same room again in this page doesn't handle every event twice.
  // sessionMigration keeps the call connected through Vonage server rotation.
  const session = OT.initSession(applicationId, sessionId, { sessionMigration: true });
  const remoteElements = new Map(); // streamId -> the SDK's <video> for that stream

  const handlers = {
    // subscribe and initPublisher stay synchronous so listeners attach before videoElementCreated fires.
    streamCreated: ({ stream }) => {
      const subscriber = session.subscribe(stream, undefined, { insertDefaultUI: false }, err => {
        if (!err) return;
        // A failed subscribe must not leave a frozen tile behind.
        remoteElements.get(stream.streamId)?.remove();
        remoteElements.delete(stream.streamId);
        console.warn(`Could not subscribe to stream ${stream.streamId}:`, err.message);
      });
      subscriber.on('videoElementCreated', ({ element }) => {
        remoteElements.set(stream.streamId, element);
        document.getElementById('remote').appendChild(element);
      });
    },
    // The SDK destroys the Subscriber and removes its element.
    streamDestroyed: ({ stream }) => remoteElements.delete(stream.streamId),

    // Transient: the SDK keeps the Publisher and Subscribers, so keep the UI mounted.
    sessionReconnecting: () => onState('reconnecting'),
    sessionReconnected: () => onState('connected'),
    // Terminal: the SDK has destroyed the Publisher and every Subscriber. Clear the app's own state.
    sessionDisconnected: ({ reason }) => {
      session.off(handlers);
      remoteElements.clear();
      onState('disconnected', reason); // 'clientDisconnected' is the user leaving, not an error
    },
  };
  session.on(handlers);

  try {
    await session.connect.promise(token);
  } catch (err) {
    session.off(handlers); // no sessionDisconnected follows a failed connect
    throw err;
  }
  onState('connected');

  const publisher = OT.initPublisher(undefined, { insertDefaultUI: false, name: identity });
  publisher.on('videoElementCreated', ({ element }) => document.getElementById('local').appendChild(element));
  try {
    await session.publish.promise(publisher);
  } catch (err) {
    publisher.destroy(); // release camera/mic before surfacing the error
    session.disconnect();
    throw err;
  }
  return { session, publisher };
}
