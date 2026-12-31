import {supabase} from './supabase';
import {validateAvatar} from './profiles-validation';
import {apiError} from './api-errors';
export {validateAvatar} from './profiles-validation';
export async function loadProfile(userId){
  const{data,error}=await supabase.from('profiles').select('id,display_name,email,phone,avatar_path,role_id,role:roles!profiles_role_id_fkey(id,name)').eq('id',userId).single();
  if(error)throw apiError(error);
  let avatarUrl='';
  if(data.avatar_path){const signed=await supabase.storage.from('profile-pictures').createSignedUrl(data.avatar_path,3600);if(!signed.error)avatarUrl=signed.data.signedUrl;}
  return {...data,avatarUrl};
}
export async function saveProfile(userId,current,{name,phone,file,removeAvatar=false}){
  let path=removeAvatar?'':current?.avatar_path||'',newPath='';
  try{
    if(file){validateAvatar(file);const extension={'image/jpeg':'jpg','image/png':'png','image/webp':'webp'}[file.type];
      newPath=`${userId}/${crypto.randomUUID()}.${extension}`;
      const{error}=await supabase.storage.from('profile-pictures').upload(newPath,file,{contentType:file.type,upsert:false});if(error)throw error;path=newPath;
    }
    const{error}=await supabase.rpc('update_profile',{p_name:name.trim(),p_phone:phone.trim(),p_avatar_path:path,p_user_id:userId});if(error)throw error;
  }catch(error){if(newPath)await supabase.storage.from('profile-pictures').remove([newPath]).catch(()=>{});throw apiError(error);}
  // Delete an old file only after the profile update is confirmed.
  if(current?.avatar_path&&current.avatar_path!==path)await supabase.storage.from('profile-pictures').remove([current.avatar_path]).catch(()=>{});
  return loadProfile(userId);
}
