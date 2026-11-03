// Template: Vonage Video client replacing Twilio `connect()` + local tracks.
// Adapt to the app's module system, framework, and DOM layout; keep its code style.
const OT = require('@vonage/client-sdk-video');

async function joinRoom(roomName) {
  const res = await fetch(`/token?roomName=${encodeURIComponent(roomName)}`);
  if (!res.ok) throw new Error(`Token request failed: ${res.status}`);
  const { applicationId, sessionId, token, identity } = await res.json();

  const session = OT.initSession(applicationId, sessionId);
  session.on('streamCreated', ({ stream }) => {
    const subscriber = session.subscribe(stream, undefined, { insertDefaultUI: false });
    subscriber.on('videoElementCreated', ({ element }) => document.getElementById('remote').appendChild(element));
  });
  await new Promise((resolve, reject) => session.connect(token, err => (err ? reject(err) : resolve())));

  const publisher = OT.initPublisher(undefined, { insertDefaultUI: false, name: identity });
  publisher.on('videoElementCreated', ({ element }) => document.getElementById('local').appendChild(element));
  try {
    await new Promise((resolve, reject) => session.publish(publisher, err => (err ? reject(err) : resolve())));
  } catch (err) {
    publisher.destroy(); // release camera/mic before surfacing the error
    session.disconnect();
    throw err;
  }
  return { session, publisher };
}
