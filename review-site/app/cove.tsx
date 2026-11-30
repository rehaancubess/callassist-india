import Image from 'next/image';

export default function Cove({
  state = 'idle',
  className = '',
  decorative = true,
}: {
  state?: 'idle' | 'listening' | 'done';
  className?: string;
  decorative?: boolean;
}) {
  return (
    <Image
      src={`/cove-${state}.png`}
      width={720}
      height={680}
      unoptimized
      className={`cove ${className}`}
      alt={decorative ? '' : 'Cove, the CallAssist companion'}
    />
  );
}
