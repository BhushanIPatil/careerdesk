import {apiError} from './api-errors.js';

let notifications = [];
let nextId = 0;
const listeners = new Set();
const timers = new Map();

function publish() {
  listeners.forEach(listener => listener());
}

export function dismissToast(id) {
  clearTimeout(timers.get(id));
  timers.delete(id);
  notifications = notifications.filter(item => item.id !== id);
  publish();
}

export function showToast(message, type = 'success') {
  if (!message) return;
  if (!['success','warning','error'].includes(type)) type = 'error';
  if (notifications.some(item => item.message === message && item.type === type)) return;
  const id = ++nextId;
  const duration = type === 'success' ? 4500 : 8000;
  notifications = [...notifications, {id, message, type, duration}];
  timers.set(id, setTimeout(() => dismissToast(id), duration));
  if (notifications.length > 5) dismissToast(notifications[0].id);
  else publish();
}

export const subscribeToToasts = listener => {
  listeners.add(listener);
  return () => listeners.delete(listener);
};
export const getToasts = () => notifications;

export function notifyError(error, fallback = 'Something went wrong. Please try again.') {
  const normalized = apiError(typeof error === 'string' ? {message:error} : error, fallback);
  showToast(normalized.message, normalized.severity === 'warning' ? 'warning' : 'error');
}
