'use strict';

// Run the real PC launcher's host against a local, synthetic room server.
const assert = require('node:assert/strict');
const dgram = require('node:dgram');
const { spawn } = require('node:child_process');
const { WebSocketServer } = require(process.env.SMS_TEST_WS_MODULE);
const rooms = require(`${process.env.SMS_TEST_LAUNCHER}/src/rooms`);

async function main() {
  const server = new WebSocketServer({ host: '127.0.0.1', port: 0 });
  await new Promise(resolve => server.once('listening', resolve));
  let host, hostInfo;
  const peers = new Map();
  let next = 1;
  server.on('connection', (socket, request) => {
    const isHost = request.url.startsWith('/v1/rooms/new');
    if (!isHost && request.url !== '/v1/rooms/KQ7M2D/join') return socket.close(4404, 'missing');
    if (isHost) host = socket;
    else { socket.id = next++; peers.set(socket.id, socket); }
    socket.on('message', (data, binary) => {
      if (binary) {
        const bytes = Buffer.from(data);
        if (isHost && bytes.length > 4) peers.get(bytes.readUInt32LE(0))?.send(bytes.subarray(4));
        else if (!isHost && socket.relay) {
          const prefix = Buffer.alloc(4); prefix.writeUInt32LE(socket.id);
          host.send(Buffer.concat([prefix, bytes]));
        }
        return;
      }
      if (String(data) === 'ping') return socket.send('pong');
      const msg = JSON.parse(String(data));
      if (isHost && msg.type === 'hello') {
        hostInfo = msg;
        socket.send(JSON.stringify({ type: 'room', code: 'KQ7M2D', key: 'cd'.repeat(16) }));
      } else if (!isHost && msg.type === 'hello') {
        host.send(JSON.stringify({ type: 'join', id: socket.id, secret: 'ab'.repeat(16), candidates: msg.candidates, name: msg.name }));
        socket.send(JSON.stringify({ type: 'host', id: socket.id, secret: 'ab'.repeat(16), candidates: hostInfo.candidates }));
      } else if (!isHost && msg.type === 'relay') {
        socket.relay = true;
        host.send(JSON.stringify({ type: 'relay', id: socket.id, reason: msg.reason }));
        socket.send(JSON.stringify({ type: 'relay' }));
      }
    });
    socket.on('close', () => { if (!isHost) { peers.delete(socket.id); if (host?.readyState === 1) host.send(JSON.stringify({ type: 'leave', id: socket.id })); } });
  });
  const base = `http://127.0.0.1:${server.address().port}`;
  const hostRoom = await rooms.host({ port: 0, name: 'PC host', build: 'ef70f022fcba', url: base, servers: [], lan: [], log: () => {} });
  const game = dgram.createSocket('udp4');
  game.on('message', (bytes, from) => game.send(bytes, from.port, from.address));
  await new Promise(resolve => game.bind(hostRoom.gamePort, '127.0.0.1', resolve));
  async function run(mode) {
    const child = spawn(process.env.SMS_TEST_ROOM_CLIENT, [base.replace('http:', 'ws:'), mode], { stdio: 'inherit' });
    const status = await new Promise((resolve, reject) => { child.once('error', reject); child.once('exit', resolve); });
    assert.equal(status, 0, `${mode} room test failed`);
  }
  try { await run('success'); await run('missing'); console.log('PC room relay and missing room passed'); }
  finally { game.close(); hostRoom.close(); server.close(); }
}
main().catch(error => { console.error(error); process.exitCode = 1; });
