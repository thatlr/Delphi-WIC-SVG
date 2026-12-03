******
For the SVG formats to be available at design time, you need to include the WindowsImaging unit
in a design-time package and install the package in the IDE.
******

The demo has 4 TPicture components placed on the form:

- Three components are containing SVG design-time images (i.e. contained within the .dfm file) using the TSvgImage
  class.

- The top-right one is loaded during the OnCreate event with a bitmap representation of the top-left SVG image.
  This involves rendering the SVG image to the exact dimensions of the client area of the containing TPicture component.
  The resulting bitmap features transparency and uses straight (not premultiplied) RGB. It is also saved to a file
  called "32bpp-BGRA-DIV5.bmp", so you can test loading such a bitmap file in other applications.
  
- In OnCreate, the middle SVG image is save via SaveToStream to a file "Chessboard.svgz".

- After the main form is displayed, both the top left image (SVG) and the top right image (BMP) are rotated by 90°
  every second. This involves recreating the internal bitmap used as cache for drawing operations.

- A horizontal splitter is included. When moved, or when the form size changes, the ISvgImage pictures are re-rendered
  from WIC's internal representation to match the size of their respective display areas, resulting in optimal quality
  of the resulting images.
  The TWICimage is also re-rendered, but using the WIC bitmap as its source. Consequently, scaling to the display
  area interpolates or extrapolates the existing pixels.Because this is done with anti-aliasing and the original bitmap
  features transparency, the resulting bitmap blends relatively smoothly over the form's background.

- If you click "Copy to clipboard" for the SVG image, the raw SVG source (.svg or .svgz) is copied to the clipboard,
  exactly as initially loaded from the .dfm file. No rotation is applied, as doing so would require recreating the XML
  from WIC's internal representation.

- If you click "Copy to clipboard" for the BMP image, a BMP reflecting the current on-screen rotation is copied, while
  retaining the original image's pixel dimensions within the TWICImage.
  You could programmatically select any rotation (always with respect to the original image) and any file
  format supported by WIC.
