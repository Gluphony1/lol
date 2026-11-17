import type { SVGProps } from "react";

type MascotId = "fox" | "bear" | "panda" | "frog" | "cat" | "rabbit" | "penguin";

type ProfileMascotIllustrationProps = SVGProps<SVGSVGElement> & {
  mascotId: string;
};

function MascotShape({ mascotId }: { mascotId: MascotId }) {
  switch (mascotId) {
    case "frog":
      return <>
        <path d="M19 47c-7-12-1-27 10-28 8-1 13 5 16 13h10c3-8 8-14 16-13 11 1 17 16 10 28 9 13 4 29-7 38-13 10-35 10-48 0-11-9-16-25-7-38Z" fill="#8dbb52" stroke="#45683d" strokeWidth="3" />
        <path d="M27 36c-1-7 1-12 5-12s7 5 7 12M61 36c0-7 3-12 7-12s6 5 5 12" fill="#a9d16a" stroke="#45683d" strokeWidth="2.5" />
        <ellipse cx="34" cy="39" rx="8" ry="9" fill="#f4f3df" /><ellipse cx="68" cy="39" rx="8" ry="9" fill="#f4f3df" />
        <ellipse cx="36" cy="40" rx="3.5" ry="5" fill="#202a22" /><ellipse cx="66" cy="40" rx="3.5" ry="5" fill="#202a22" />
        <path d="M30 62c10 11 31 11 42 0" fill="none" stroke="#34533b" strokeWidth="3.5" strokeLinecap="round" />
        <path d="M24 56c4-3 8-3 12 0M65 56c4-3 8-3 12 0" fill="none" stroke="#d58b7a" strokeWidth="3" strokeLinecap="round" />
        <circle cx="46" cy="53" r="1.8" fill="#45683d" /><circle cx="56" cy="53" r="1.8" fill="#45683d" />
      </>;
    case "fox":
      return <>
        <path d="m19 39 6-25 20 15h10l20-15 6 25 1 16c0 19-15 31-32 31S18 74 18 55l1-16Z" fill="#cf7b45" stroke="#6f4839" strokeWidth="3" />
        <path d="m24 22 14 11-13 2-2-13ZM76 22 62 33l13 2 2-13Z" fill="#f4cba8" />
        <path d="M25 56c5-8 13-9 20-3v7c-7 6-15 5-20-4ZM75 56c-5-8-13-9-20-3v7c7 6 15 5 20-4Z" fill="#f7eee0" />
        <path d="M29 48h12M59 48h12" stroke="#322821" strokeWidth="3.4" strokeLinecap="round" />
        <path d="M30 70c9 8 31 8 40 0l-20-18-20 18Z" fill="#f1e2ce" />
        <path d="m46 62 4-4 4 4-4 4-4-4Z" fill="#272321" />
      </>;
    case "bear":
      return <>
        <circle cx="27" cy="29" r="14" fill="#a87c5f" stroke="#654c40" strokeWidth="3" /><circle cx="73" cy="29" r="14" fill="#a87c5f" stroke="#654c40" strokeWidth="3" />
        <path d="M18 51c0-19 14-32 32-32s32 13 32 32v10c0 17-14 28-32 28S18 78 18 61V51Z" fill="#ba9070" stroke="#654c40" strokeWidth="3" />
        <circle cx="27" cy="29" r="6" fill="#e9c9ae" /><circle cx="73" cy="29" r="6" fill="#e9c9ae" />
        <ellipse cx="50" cy="64" rx="17" ry="12" fill="#ead5bd" /><circle cx="50" cy="58" r="4" fill="#342923" />
        <path d="M50 62v5m0 0c-4 5-8 4-10 2m10-2c4 5 8 4 10 2" fill="none" stroke="#634a3d" strokeWidth="2.4" strokeLinecap="round" />
        <circle cx="35" cy="50" r="2.7" fill="#302820" /><circle cx="65" cy="50" r="2.7" fill="#302820" />
      </>;
    case "panda":
      return <>
        <circle cx="27" cy="29" r="15" fill="#292d31" /><circle cx="73" cy="29" r="15" fill="#292d31" />
        <path d="M18 52c0-20 14-33 32-33s32 13 32 33v9c0 17-14 28-32 28S18 78 18 61v-9Z" fill="#f0eee7" stroke="#8c8d88" strokeWidth="3" />
        <ellipse cx="35" cy="51" rx="8" ry="11" transform="rotate(25 35 51)" fill="#292d31" /><ellipse cx="65" cy="51" rx="8" ry="11" transform="rotate(-25 65 51)" fill="#292d31" />
        <circle cx="37" cy="52" r="3" fill="#fff" /><circle cx="63" cy="52" r="3" fill="#fff" />
        <ellipse cx="50" cy="69" rx="13" ry="9" fill="#fff" /><path d="m47 64 3-3 3 3-3 3-3-3Z" fill="#302a28" />
        <path d="M50 67v4m0 0c-3 4-6 3-8 1m8-1c3 4 6 3 8 1" fill="none" stroke="#55504d" strokeWidth="2" strokeLinecap="round" />
      </>;
    case "cat":
      return <>
        <path d="m18 43 5-27 22 17h10l22-17 5 27v16c0 19-14 30-32 30S18 78 18 59V43Z" fill="#9897b3" stroke="#56586e" strokeWidth="3" />
        <path d="m25 25 13 11-14 1-1-12ZM75 25 62 36l14 1 1-12Z" fill="#e8a4ad" />
        <path d="M29 51h13m16 0h13" stroke="#252733" strokeWidth="3.2" strokeLinecap="round" />
        <path d="M31 68c6-7 12-7 19 0 7-7 13-7 19 0" fill="none" stroke="#f3d9dc" strokeWidth="3" strokeLinecap="round" />
        <path d="m47 62 3-3 3 3-3 3-3-3Z" fill="#e39ca5" />
        <path d="m25 64-12-2m13 7-12 2m61-7 12-2m-13 7 12 2" stroke="#e7dce5" strokeWidth="2" strokeLinecap="round" />
      </>;
    case "rabbit":
      return <>
        <path d="M34 52c-12-17-16-41-5-44 12-3 20 21 22 39 3-18 10-42 22-39 11 3 6 27-6 44 13 5 20 15 20 28 0 18-16 27-37 27s-37-9-37-27c0-13 8-23 21-28Z" fill="#d8c3aa" stroke="#776b63" strokeWidth="3" />
        <path d="M32 15c5 4 10 18 12 33M68 15c-5 4-10 18-12 33" stroke="#e8a4ad" strokeWidth="7" strokeLinecap="round" />
        <circle cx="37" cy="61" r="3" fill="#302a28" /><circle cx="63" cy="61" r="3" fill="#302a28" />
        <path d="m47 69 3-3 3 3-3 3-3-3Zm3 3v5m0 0c-3 4-6 3-8 1m8-1c3 4 6 3 8 1" fill="#ba777c" stroke="#765b56" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round" />
      </>;
    case "penguin":
      return <>
        <path d="M50 17c20 0 32 17 32 42v11c0 16-13 25-32 25S18 86 18 70V59c0-25 12-42 32-42Z" fill="#34495b" stroke="#23313d" strokeWidth="3" />
        <path d="M31 62c0-16 7-27 19-27s19 11 19 27v12c0 10-8 16-19 16s-19-6-19-16V62Z" fill="#f0eee7" />
        <circle cx="39" cy="48" r="3" fill="#f7f5eb" /><circle cx="61" cy="48" r="3" fill="#f7f5eb" />
        <path d="m44 55 6-4 6 4-6 7-6-7Z" fill="#e7a954" />
        <path d="M28 82c-6 2-10 4-13 8 9 3 17 1 23-3m47-5c6 2 10 4 13 8-9 3-17 1-23-3" fill="#e7a954" />
      </>;
  }
}

export function ProfileMascotIllustration({ mascotId, ...props }: ProfileMascotIllustrationProps) {
  if (!["fox", "bear", "panda", "frog", "cat", "rabbit", "penguin"].includes(mascotId)) return null;
  return <svg viewBox="0 0 100 100" fill="none" role="presentation" focusable="false" {...props}>
    <circle cx="50" cy="50" r="47" fill="var(--profile-accent, #606b78)" opacity=".13" />
    <MascotShape mascotId={mascotId as MascotId} />
  </svg>;
}
