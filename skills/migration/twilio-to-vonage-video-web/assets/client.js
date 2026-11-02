// Template: Vonage Video client replacing Twilio `connect()` + local tracks.
// Adapt to the app's module system, framework, and DOM layout; keep its code style.
const OT = require('@vonage/client-sdk-video');

async function joinRoom(roomName) {
  const res = await fetch(`/token?roomName=${encodeURIComponent(roomName)}`);
  if (!res.ok) throw new Error(`Token request failed: ${res.status}`);
  const { applicationId, sessionId, token, identity } = await res.json();

  const session = OT.initSession(applicationId, sessionId);
  // subscribe and initPublisher stay synchronous so listeners attach before videoElementCreated fires.
  session.on('streamCreated', ({ stream }) => {
    const subscriber = session.subscribe(stream, undefined, { insertDefaultUI: false });
    subscriber.on('videoElementCreated', ({ element }) => document.getElementById('remote').appendChild(element));
  });
  await session.connect.promise(token);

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
