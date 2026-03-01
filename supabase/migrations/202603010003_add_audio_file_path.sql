-- Add audio file path column to track local audio files
alter table public.transcript_requests
  add column if not exists audio_file_path text,
  add column if not exists has_audio_file boolean default false;

-- Add index for faster lookups
create index if not exists transcript_requests_audio_file_path_idx
  on public.transcript_requests(audio_file_path)
  where audio_file_path is not null;
