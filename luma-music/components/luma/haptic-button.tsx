"use client";

import { useAnimationControls, useReducedMotion, motion } from "motion/react";
import type { ComponentProps, MouseEventHandler } from "react";

type HapticPattern = "play" | "heart";

type HapticButtonProps = Omit<ComponentProps<typeof motion.button>, "onClick"> & {
  feedback?: HapticPattern;
  onClick?: MouseEventHandler<HTMLButtonElement>;
};

export function HapticButton({ feedback = "play", className = "", onClick, type = "button", ...props }: HapticButtonProps) {
  const controls = useAnimationControls();
  const reducedMotion = useReducedMotion();

  const handleClick = (event: Parameters<MouseEventHandler<HTMLButtonElement>>[0]) => {
    if (typeof window !== "undefined" && window.matchMedia?.("(pointer: coarse)").matches) {
      try {
        const hapticsEnabled = window.localStorage.getItem("luma:haptics-enabled") !== "0";
        if (hapticsEnabled) navigator.vibrate?.(feedback === "heart" ? [12, 24, 12] : 14);
      } catch {
        // Haptics are optional and can be unavailable in embedded browsers.
      }
    }
    if (!reducedMotion) {
      void controls.start({
        scale: feedback === "heart" ? [0.85, 1.18, 0.94, 1.04, 1] : [0.89, 1.05, 0.975, 1.01, 1],
        x: feedback === "play" ? [0, -1, 1, -1, 0] : 0,
        y: feedback === "play" ? [0, 2, -1, 0, 0] : [0, -1, 1, 0, 0],
        transition: {
          duration: feedback === "heart" ? 0.28 : 0.23,
          times: [0, 0.28, 0.56, 0.78, 1],
          ease: [0.16, 1, 0.3, 1],
        },
      });
    }
    onClick?.(event);
  };

  return (
    <motion.button
      {...props}
      type={type}
      onClick={handleClick}
      animate={controls}
      whileTap={reducedMotion ? undefined : { scale: 0.96 }}
      data-haptic={feedback}
      className={`luma-haptic-button${className ? ` ${className}` : ""}`}
    />
  );
}
