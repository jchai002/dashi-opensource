import { describe, it, expect, beforeEach } from "vitest"
import { Application } from "@hotwired/stimulus"
import CarouselController from "controllers/carousel_controller"

function mountCarousel(imageCount) {
  document.body.innerHTML = `
    <div data-controller="carousel">
      <div data-carousel-target="track" style="">
        ${Array.from({ length: imageCount }, (_, i) => `<div>Image ${i + 1}</div>`).join("")}
      </div>
      <span data-carousel-target="counter"></span>
      <button data-action="carousel#prev">Prev</button>
      <button data-action="carousel#next">Next</button>
    </div>
  `
  const app = Application.start(document.documentElement)
  app.register("carousel", CarouselController)
  // Stimulus connects on next microtask
  return new Promise((resolve) => setTimeout(resolve, 0))
}

describe("CarouselController", () => {
  beforeEach(async () => {
    await mountCarousel(3)
  })

  it("starts at index 0", () => {
    const counter = document.querySelector("[data-carousel-target='counter']")
    // Counter is not updated until a slide action — starts empty
    expect(counter.textContent).toBe("")
  })

  it("advances to next slide on next()", async () => {
    document.querySelector("[data-action='carousel#next']").click()
    await new Promise((r) => setTimeout(r, 0))

    const track = document.querySelector("[data-carousel-target='track']")
    expect(track.style.transform).toBe("translateX(-100%)")

    const counter = document.querySelector("[data-carousel-target='counter']")
    expect(counter.textContent).toBe("2 / 3")
  })

  it("wraps around from last to first", async () => {
    const next = document.querySelector("[data-action='carousel#next']")
    next.click()
    next.click()
    next.click()
    await new Promise((r) => setTimeout(r, 0))

    const track = document.querySelector("[data-carousel-target='track']")
    expect(track.style.transform).toBe("translateX(-0%)")

    const counter = document.querySelector("[data-carousel-target='counter']")
    expect(counter.textContent).toBe("1 / 3")
  })

  it("goes to last slide when pressing prev from first", async () => {
    document.querySelector("[data-action='carousel#prev']").click()
    await new Promise((r) => setTimeout(r, 0))

    const track = document.querySelector("[data-carousel-target='track']")
    expect(track.style.transform).toBe("translateX(-200%)")

    const counter = document.querySelector("[data-carousel-target='counter']")
    expect(counter.textContent).toBe("3 / 3")
  })
})
