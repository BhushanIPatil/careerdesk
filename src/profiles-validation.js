export const AVATAR_TYPES=['image/jpeg','image/png','image/webp'];
export function validateAvatar(file){
  if(!AVATAR_TYPES.includes(file.type))throw Error('Choose a JPEG, PNG, or WebP image.');
  if(file.size>5*1024*1024)throw Error('Choose an image smaller than 5 MB.');
}
