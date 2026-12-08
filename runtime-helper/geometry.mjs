import { ProtocolError } from './protocol.mjs';

const SHAPE_KINDS = new Set(['rect', 'line', 'arc', 'poly', 'text']);
const MAX_SHAPES = 512;
const MAX_POINTS = 16;
const MAX_STRING = 64;
const MAX_COORD = 1e4;

function invalid(message) {
  return new ProtocolError('invalid_params', message);
}

function isObject(value) {
  return value !== null && typeof value === 'object' && !Array.isArray(value);
}

function finite(value) {
  return typeof value === 'number' && Number.isFinite(value);
}

function coordinate(value, label, index) {
  if (!finite(value) || Math.abs(value) > MAX_COORD) {
    throw invalid(`Geometry shape ${index} has an invalid ${label}.`);
  }
  return value;
}

function text(value, label, index) {
  if (typeof value !== 'string' || value.length === 0 || value.length > MAX_STRING) {
    throw invalid(`Geometry shape ${index} has an invalid ${label}.`);
  }
  return value;
}

export function normalizeGeometry(raw, options = {}) {
  if (!isObject(raw)) {
    throw invalid('Geometry payload must be an object.');
  }
  const shapes = raw.shapes;
  if (!Array.isArray(shapes) || shapes.length === 0 || shapes.length > (options.max_shapes ?? MAX_SHAPES)) {
    throw invalid('Geometry shapes are missing or out of bounds.');
  }
  const normalized = shapes.map((shape, index) => {
    if (!isObject(shape) || !SHAPE_KINDS.has(shape.kind)) {
      throw invalid(`Geometry shape ${index} has an unknown kind.`);
    }
    const out = { kind: shape.kind };
    for (const key of ['x', 'y', 'w', 'h', 'r', 'from', 'to']) {
      if (shape[key] !== undefined) {
        out[key] = coordinate(shape[key], key, index);
      }
    }
    if (shape.alpha !== undefined) {
      if (!finite(shape.alpha) || shape.alpha < 0 || shape.alpha > 1) {
        throw invalid(`Geometry shape ${index} has an invalid alpha.`);
      }
      out.alpha = shape.alpha;
    }
    if (shape.color !== undefined) {
      out.color = text(shape.color, 'color', index);
    }
    if (shape.text !== undefined) {
      out.text = text(shape.text, 'text', index);
    }
    if (typeof shape.fill === 'boolean') {
      out.fill = shape.fill;
    }
    if (typeof shape.stroke === 'boolean') {
      out.stroke = shape.stroke;
    }
    if (shape.points !== undefined) {
      if (!Array.isArray(shape.points) || shape.points.length > MAX_POINTS || shape.points.length < 2) {
        throw invalid(`Geometry shape ${index} has invalid points.`);
      }
      out.points = shape.points.map((point) => ({
        x: coordinate(point?.x, 'point x', index),
        y: coordinate(point?.y, 'point y', index),
      }));
    }
    return out;
  });

  const result = { shapes: normalized };
  const stream_id = raw.stream_id ?? 'native-1';
  if (typeof stream_id !== 'string' || stream_id.length === 0 || stream_id.length > MAX_STRING) {
    throw invalid('Geometry stream_id is invalid.');
  }
  result.stream_id = stream_id;
  const view = raw.view ?? 'steps';
  if (typeof view !== 'string' || view.length > MAX_STRING) {
    throw invalid('Geometry view is invalid.');
  }
  result.view = view;
  if (raw.widget_id !== undefined) {
    result.widget_id = text(raw.widget_id, 'widget_id', 0);
  }
  if (raw.widget_type !== undefined) {
    result.widget_type = text(raw.widget_type, 'widget_type', 0);
  }
  for (const key of ['seq', 'time', 'phase']) {
    if (raw[key] !== undefined) {
      if (!finite(raw[key]) || raw[key] < 0) {
        throw invalid(`Geometry ${key} is invalid.`);
      }
      result[key] = raw[key];
    }
  }
  return result;
}
