type SplashScreenProps = {
  visible: boolean;
  status: string;
};

export function SplashScreen({ visible, status }: SplashScreenProps) {
  return (
    <div
      className={`luma-splash fixed inset-0 z-50 grid place-items-center bg-black text-zinc-200 transition-opacity duration-500 ease-out motion-reduce:transition-none${visible ? " is-visible" : " is-hidden"}`}
      aria-hidden={!visible}
      aria-live="polite"
      role="status"
    >
      <div className="luma-splash-content flex flex-col items-center">
        <div className="luma-splash-mark" role="img" aria-label="Luma">
          <span className="luma-splash-orbit" aria-hidden="true" />
          <i className="luma-eq-bar luma-splash-bar" /><i className="luma-eq-bar luma-splash-bar" /><i className="luma-eq-bar luma-splash-bar" />
        </div>
        <span className="luma-splash-wordmark" aria-hidden="true">LUMA</span>
        <p className="luma-splash-status mt-6 text-sm font-mono tracking-widest uppercase text-zinc-500 animate-pulse motion-reduce:animate-none">{status}</p>
      </div>
    </div>
  );
}
