export function createOscPeer() {
  const peer = {
    attempts: [],
    messages: [],
    closed: 0,
  };

  peer.connect = (host, port) => {
    peer.attempts.push({ host, port });
    return {
      send(message) {
        peer.messages.push({ host, port, message });
      },
      close() {
        peer.closed += 1;
      },
    };
  };

  peer.reset = () => {
    peer.attempts = [];
    peer.messages = [];
    peer.closed = 0;
  };

  return peer;
}

export default createOscPeer;
