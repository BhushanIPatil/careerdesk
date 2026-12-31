export function apiError(error, fallback = 'Could not complete the request. Please try again.') {
  const code = error?.code;
  let message = error?.message || fallback;
  let severity = error?.severity || 'error';
  if (code === '23503') message = 'This record is linked to other records. Update or remove those links first.';
  if (code === '23505') message = 'A record with these details already exists.';
  if (code === '23514' || code === '22P02' || code === '23502') message = 'Some required values are invalid. Review the form and try again.';
  if (code === 'invalid_credentials') message = 'Incorrect credentials. Please check your email or mobile number and password.';
  if (code === 'current_password_mismatch') message = 'Your current password is incorrect.';
  if (code === '42501' && !error?.message) message = 'You do not have permission to perform this action.';
  if (['23503','23505','23514','22P02','23502','invalid_credentials','current_password_mismatch','weak_password','same_password','40001','40P01'].includes(code) || /DATA_CONFLICT|changed\. Refresh|already exists|Import cancelled|^Choose |^Enter |^Assign at least|^Cannot reduce|^Partial payments are disabled/i.test(message)) severity = 'warning';
  return Object.assign(new Error(message),{code,severity});
}
