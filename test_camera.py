import cv2

# Mo webcam laptop
camera = cv2.VideoCapture(0, cv2.CAP_DSHOW)

if not camera.isOpened():
    print("Khong the mo webcam!")
    exit()

print("Webcam da ket noi thanh cong!")
print("Nhan Q de thoat.")

while True:
    # Doc tung khung hinh
    success, frame = camera.read()

    if not success:
        print("Khong doc duoc khung hinh!")
        break

    # Lat anh nhu guong
    frame = cv2.flip(frame, 1)

    # Hien thi webcam
    cv2.imshow("Driver Fatigue Detection - Chung", frame)

    # Nhan Q de thoat
    if cv2.waitKey(1) & 0xFF == ord('q'):
        break

camera.release()
cv2.destroyAllWindows()
