import assert from 'node:assert/strict';
import { normalizeGeometry } from '../../runtime-helper/geometry.mjs';
import { ProtocolError } from '../../runtime-helper/protocol.mjs';

export default [
  {
    name: 'geometry shapes are bounded and preserved',
    async fn() {
      const raw = {
        stream_id: 'native-1', source: 'native', view: 'steps', seq: 2,
        time: 3.5, phase: 0.5, widget_id: 'inline_pianoroll_0', widget_type: '_pianoroll',
        shapes: [
          { kind: 'rect', x: 10, y: 20, w: 40, h: 5, color: 'red', alpha: 0.8, fill: true },
          { kind: 'text', x: 12, y: 22, text: 'c4', color: 'white' },
          { kind: 'poly', points: [{ x: 1, y: 2 }, { x: 3, y: 4 }], color: 'white' },
          { kind: 'arc', x: 30, y: 30, r: 4, from: 0, to: 6 },
        ],
      };
      const result = normalizeGeometry(raw);
      assert.equal(result.shapes.length, 4);
      assert.equal(result.shapes[0].fill, true);
      assert.equal(result.shapes[1].text, 'c4');
      assert.equal(result.widget_type, '_pianoroll');
      assert.equal(result.phase, 0.5);
      assert.throws(
        () => normalizeGeometry({ shapes: new Array(513).fill({ kind: 'rect' }) }),
        (error) => error instanceof ProtocolError && error.code === 'invalid_params',
      );
      assert.throws(
        () => normalizeGeometry({ shapes: [{ kind: 'rect', x: 1e9 }] }),
        (error) => error instanceof ProtocolError && error.code === 'invalid_params',
      );
      assert.throws(
        () => normalizeGeometry({ shapes: [{ kind: 'unknown' }] }),
        (error) => error instanceof ProtocolError && error.code === 'invalid_params',
      );
    },
  },
];
