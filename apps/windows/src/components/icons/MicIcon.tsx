interface MicIconProps {
  size?: number;
  className?: string;
  color?: string;
}

export function MicIcon({ size = 24, className = '', color = 'currentColor' }: MicIconProps) {
  return (
    <svg
      width={size}
      height={size}
      viewBox="0 0 512 512"
      fill="none"
      xmlns="http://www.w3.org/2000/svg"
      className={className}
      style={{ color }}
    >
      {/* Main mic body */}
      <path
        d="M256 120C222.863 120 196 146.863 196 180V280C196 313.137 222.863 340 256 340C289.137 340 316 313.137 316 280V180C316 146.863 289.137 120 256 120Z"
        fill="currentColor"
      />

      {/* Sound waves */}
      <rect x="150" y="210" width="16" height="40" rx="8" fill="currentColor" fillOpacity="0.6"/>
      <rect x="346" y="210" width="16" height="40" rx="8" fill="currentColor" fillOpacity="0.6"/>
      <rect x="115" y="225" width="12" height="15" rx="6" fill="currentColor" fillOpacity="0.4"/>
      <rect x="385" y="225" width="12" height="15" rx="6" fill="currentColor" fillOpacity="0.4"/>

      {/* Mic stand */}
      <path
        d="M336 280C336 324.183 300.183 360 256 360C211.817 360 176 324.183 176 280"
        stroke="currentColor"
        strokeWidth="24"
        strokeLinecap="round"
        fill="none"
      />
      <path
        d="M256 360V410"
        stroke="currentColor"
        strokeWidth="24"
        strokeLinecap="round"
        fill="none"
      />
    </svg>
  );
}
