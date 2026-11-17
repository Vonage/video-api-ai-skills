// Template: Vonage token endpoint replacing Twilio AccessToken/VideoGrant (Node, Express).
// `app`, `requireAuth`, and `userMayJoinRoom` stand for the app's existing server, authentication,
// and room authorization. Never issue a token to an unauthenticated caller or let the caller choose its identity.
// Env: VONAGE_APPLICATION_ID, VONAGE_PRIVATE_KEY (path to private.key or its contents)
const { Video } = require('@vonage/video');

const video = new Video({
  applicationId: process.env.VONAGE_APPLICATION_ID,
  privateKey: process.env.VONAGE_PRIVATE_KEY,
});

// Twilio creates rooms by name on connect; Vonage needs a sessionId per room.
// Dev only: use a shared store (DB/cache) in production.
const sessions = new Map();
function sessionIdFor(roomName) {
  if (!sessions.has(roomName)) {
    const sessionId = video.createSession({}).then(s => s.sessionId);
    // Forget only a failed creation, so the next request retries. A later token error must not
    // drop a room people are already in.
    sessionId.catch(() => {
      if (sessions.get(roomName) === sessionId) sessions.delete(roomName);
    });
    sessions.set(roomName, sessionId);
  }
  return sessions.get(roomName);
}

app.get('/token', requireAuth, async (req, res) => {
  const roomName = String(req.query.roomName || '');
  if (!roomName) return res.status(400).json({ error: 'roomName is required' });
  if (!(await userMayJoinRoom(req.user, roomName))) return res.status(403).json({ error: 'Not allowed in this room' });
  const identity = String(req.user.id); // from the authenticated principal, never from the client
  try {
    const sessionId = await sessionIdFor(roomName);
    const token = video.generateClientToken(sessionId, {
      role: 'publisher',
      data: identity.slice(0, 1000), // visible to other participants
      expireTime: Math.floor(Date.now() / 1000) + 4 * 60 * 60, // epoch seconds, max 24 h
    });
    res.json({ applicationId: process.env.VONAGE_APPLICATION_ID, sessionId, token, identity });
  } catch {
    res.status(500).json({ error: 'Could not create session or token' });
  }
});
