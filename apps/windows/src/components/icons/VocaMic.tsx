interface VocaMicProps {
  size?: number;
  className?: string;
}

export function VocaMic({ size = 24, className = '' }: VocaMicProps) {
  return (
    <svg
      width={size}
      height={size}
      viewBox="0 0 512 512"
      fill="none"
      xmlns="http://www.w3.org/2000/svg"
      className={className}
    >
      <rect width="512" height="512" rx="110" fill="url(#paint0_linear)"/>

      <path d="M256 120C222.863 120 196 146.863 196 180V280C196 313.137 222.863 340 256 340C289.137 340 316 313.137 316 280V180C316 146.863 289.137 120 256 120Z" fill="white"/>

      <rect x="150" y="210" width="16" height="40" rx="8" fill="white" fillOpacity="0.6"/>
      <rect x="346" y="210" width="16" height="40" rx="8" fill="white" fillOpacity="0.6"/>
      <rect x="115" y="225" width="12" height="15" rx="6" fill="white" fillOpacity="0.4"/>
      <rect x="385" y="225" width="12" height="15" rx="6" fill="white" fillOpacity="0.4"/>

      <path d="M336 280C336 324.183 300.183 360 256 360C211.817 360 176 324.183 176 280" stroke="white" strokeWidth="24" strokeLinecap="round"/>
      <path d="M256 360V410" stroke="white" strokeWidth="24" strokeLinecap="round"/>

      <defs>
        <linearGradient id="paint0_linear" x1="0" y1="0" x2="512" y2="512" gradientUnits="userSpaceOnUse">
          <stop stopColor="#4F46E5"/>
          <stop offset="1" stopColor="#9333EA"/>
        </linearGradient>
      </defs>
    </svg>
  );
}
